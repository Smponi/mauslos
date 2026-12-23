// Shaders of the paper landscape. Light and grade follow the launch film.
const HEAD = `#version 300 es
precision highp float;precision highp int;precision highp sampler2D;
`;

// The grade: a soft shoulder for paper white, a touch of contrast, dithering against banding.
const GRADE = `float grain(vec2 p){return (fract(52.9829189*fract(dot(p,vec2(.06711056,.00583715))))-.5)/255.;}
vec4 grade(vec3 c,float a){c*=1.03;
float l=dot(c,vec3(.2126,.7152,.0722));c=max(mix(vec3(l),c,1.06),0.);
vec3 x=max(c-.84,0.);c=mix(c,.84+.16*(1.-exp(-x/.17)),step(.84,c));
c=mix(c*12.92,1.055*pow(max(c,vec3(1e-6)),vec3(1./2.4))-.055,step(.0031308,c));c=mix(c,c*c*(3.-2.*c),.1);
return vec4(clamp(c+grain(gl_FragCoord.xy),0.,1.)*a,a);}
`;
// What goes straight to the canvas is graded right away (uSeed < 0). Everything else is kept in 8 bits a channel as the
// root of the light: fine steps in the shadows, room above paper white. The grain moves from rendering to rendering, so
// that an average has all the steps in between.
const PUT = `out vec4 o;uniform float uSeed;
${GRADE}void put(vec3 c,float a){o=uSeed<0.?grade(c,a):vec4(sqrt(clamp(c*.5,0.,1.))+grain(gl_FragCoord.xy+uSeed),1.)*a;}
`;

const SKY = `uniform vec3 uHorizon,uZenith;uniform vec2 uSkyR;
vec3 sky(float z){return mix(uHorizon,uZenith,smoothstep(uSkyR.x,uSkyR.y,z));}
`;
const LIGHT = `uniform mat4 uSun;uniform vec3 uL,uEye,uKey,uSky,uBounce;uniform float uTexel;
vec3 toSun(vec3 p,vec3 n){float s=clamp(1.-dot(n,uL),0.,1.);return (uSun*vec4(p+n*uTexel*(.7+2.*s)+uL*uTexel*.8,1.)).xyz*.5+.5;}
vec3 ambient(vec3 n){return uSky*(.55+.45*n.z)+uBounce*.3*(.6-.4*n.z);}
`;
const HAZE = `${SKY}uniform vec2 uAir;
vec4 haze(vec3 p){vec3 d=p-uEye;float t=length(d);return vec4(sky(max(0.,d.z/t)),1.-exp(-pow(max(0.,t-uAir.y)*uAir.x,1.35)));}
`;
// 3 × 3 texels of the sun's depth, compared by hand
const LIT = `uniform sampler2D uMap;uniform vec2 uJit;
float lit(vec3 c){if(any(lessThan(c,vec3(0.)))||any(greaterThan(c,vec3(1.))))return 1.;
vec2 u=c.xy*vec2(textureSize(uMap,0))-1.+uJit,f=fract(u);ivec2 i=ivec2(floor(u));float a=0.;
vec3 wx=vec3(1.-f.x,1.,f.x),wy=vec3(1.-f.y,1.,f.y);
for(int y=0;y<3;y++)for(int x=0;x<3;x++)a+=wx[x]*wy[y]*step(c.z-.0004,dot(texelFetch(uMap,i+ivec2(x,y),0).rgb,vec3(1.,1./255.,1./65025.)));return a*.25;}
`;
const PLACE = `uniform mat4 uVP;uniform vec4 uGroup;uniform vec2 uPivot;uniform float uStep;out vec3 vP;
void place(vec2 p,float k){vP=vec3(uGroup.xy+(p-uPivot)*uGroup.w,uGroup.z+k*uStep*uGroup.w);gl_Position=uVP*vec4(vP,1.);}
`;
const CLIP = `uniform vec4 uClip;uniform float uClipR;
float beyond(vec2 p){vec2 q=abs(p-uClip.xy)-uClip.zw+uClipR;return min(max(q.x,q.y),0.)+length(max(q,0.))-uClipR;}
`;

/** Light and shade of a printed relief, from the slope. */
const RELIEF = `float hill(vec2 g){float l=length(g)+1e-6;return 1.+clamp(dot(g,vec2(-.55,.6))*min(.6,l*.55)/l*1.15,-.42,.22);}
`;

// ── The map while it lies flat ──
// The sheets are half a point thick then: a smooth surface is enough, and their edges are drawn where the relief crosses
// a sheet's height, each with as much of its wall as the eye would see. One pass, smooth edges, no shadows but the flag's.
export const MAP_V = `${HEAD}${PLACE}uniform sampler2D uRelief;uniform vec4 uFrame,uGrid;uniform int uAcross;out vec2 vR;
void main(){int c=gl_VertexID/6,i=gl_VertexID%6;ivec2 q=ivec2(c%uAcross,c/uAcross)+ivec2(i==1||i==2||i==4,i==2||i==4||i==5);
vec2 p=uGrid.xy+vec2(q)*uGrid.zw;vR=(p-uFrame.xy)*uFrame.zw;place(p*vec2(1.,-1.),textureLod(uRelief,vR,0.).x);}`;
export const MAP_F = `${HEAD}in vec3 vP;in vec2 vR;${PUT}${LIGHT}${LIT}${CLIP}${RELIEF}uniform float uStep;uniform sampler2D uRelief;uniform vec4 uFlag;uniform vec3 uRamp[34];
vec3 ink(vec3 a){return mix(a,a*a*1.12,.35);}
void main(){float d=beyond(vP.xy),e=clamp(.5-d/fwidth(d),0.,1.);vec4 r=texture(uRelief,vR);vec3 v=vP-uEye;
float n=floor(r.x+.5),w=1./max(fwidth(r.x),1e-4),foot=r.x+dot(r.zw,v.xy)/v.z*uStep/6.;
float up=clamp((r.x-n)*w+.5,0.,1.),low=min(clamp(.5-(foot-n)*w,0.,1.),1.-up),f=r.x-n;
int k=clamp(int(n),0,33);vec3 A=uRamp[k],B=uRamp[max(k-1,0)];if(k==0){up=1.;low=0.;}
float s=1.;if(uFlag.w>0.&&distance(vP.xy,uFlag.xy)<uFlag.z)s=lit(toSun(vP,vec3(0.,0.,1.)));
float relief=hill(r.zw);
vec3 sun=uKey*uL.z*s,amb=ambient(vec3(0.,0.,1.));
vec3 c=ink(A*relief)*(sun+amb*mix(r.y*(1.-.136*smoothstep(.55,1.,f)),1.,.55))*up+ink(B*relief)*(sun+amb*mix(r.y*(1.-.136*smoothstep(.55,1.,f+1.)),1.,.55))*low;
float wall=1.-up-low;if(wall>0.){vec3 m=normalize(vec3(r.zw+1e-5,0.));
c+=ink(mix((A+B)*.5,vec3(.97,.95,.90),.42))*(uKey*max(dot(m,uL),0.)*s+ambient(m)*mix(r.y*.81,1.,.55))*wall;}
if(e<=0.)discard;put(c,e);}`;

// ── The mountains ──
const SHEET = `layout(location=0) in vec2 aP;layout(location=1) in float aK;layout(location=2) in vec3 aN;${PLACE}`;
const PACK = `out vec4 o;vec4 pack(float z){vec3 e=fract(z*vec3(1.,255.,65025.));return vec4(e-e.yzz*vec3(1./255.,1./255.,0.),1.);}
`;
// Depth seen from the sun, packed into an ordinary colour texture. Depth textures would be shorter, but WebKit loses
// their contents when one frame draws several renderings.
export const LAND_DV = `${HEAD}${SHEET}void main(){place(aP*.25,aK);}`;
export const LAND_D = `${HEAD}${PACK}void main(){o=pack(gl_FragCoord.z);}`;
/** While the map is still a window it ends at the window's edge. */
export const CUT_D = `${HEAD}in vec3 vP;${PACK}${CLIP}void main(){if(beyond(vP.xy)>0.)discard;o=pack(gl_FragCoord.z);}`;

// What hardly changes over a piece of paper is worked out at its corners: colour, sun and sky, haze, the way to the sun.
export const LAND_V = `${HEAD}${SHEET}${LIGHT}${HAZE}uniform vec4 uFrame;uniform float uFlat;
out vec3 vA,vD,vE,vQ,vR;out vec4 vH;
void main(){place(aP*.25,aK);float h=aK/34.;bool wall=aN.xy!=vec2(0.);
vec3 a=mix(vec3(.24,.38,.23),vec3(.45,.58,.33),smoothstep(.02,.22,h));
a=mix(a,vec3(.80,.70,.50),smoothstep(.22,.42,h));a=mix(a,vec3(.90,.83,.72),smoothstep(.42,.62,h));
a=mix(a,vec3(.96,.955,.94),smoothstep(.62,.8,h));
a*=1.-uFlat*(.05*step(1.,mod(aK,2.))+.2*smoothstep(.4,.75,h));
if(aK<.5)a=vec3(.27,.49,.60);
vec3 n=wall?normalize(vec3(aN.xy,0.)):vec3(0.,0.,1.);float ao=1.;
if(wall){a=mix(a,vec3(.97,.95,.90),.42);ao=mix(abs(aN.z)*(aN.z<0.?.62:1.),1.,uFlat*.55);}
vA=a;vD=uKey*max(dot(n,uL),0.);vE=ambient(n)*ao;vQ=toSun(vP,n);vH=haze(vP);
vR=vec3((aP*vec2(.25,-.25)-uFrame.xy)*uFrame.zw,wall?-1.:aK);}`;
const LAND = (cut: string): string => `${HEAD}in vec3 vP,vA,vD,vE,vQ,vR;in vec4 vH;${PUT}${LIT}${CLIP}${RELIEF}uniform float uFlat;uniform sampler2D uRelief;
void main(){${cut}vec3 a=vA,e=vE;
if(vR.z>=0.){vec4 r=texture(uRelief,vR.xy);a*=mix(1.,hill(r.zw),uFlat);
e*=mix(r.y*(1.-.34*smoothstep(.55,1.,r.x-vR.z)*(1.-uFlat*.6)),1.,uFlat*.55);}
a=mix(a,a*a*1.12,uFlat*.35);put(mix(a*(vD*lit(vQ)+e),vH.rgb,vH.a),1.);}`;
// A shader that may throw pixels away has to paint everything it hides, so there is one that never does.
export const LAND_F = LAND('');
export const LAND_CUT_F = LAND('if(beyond(vP.xy)>0.)discard;');

export const SOLID_V = `${HEAD}
layout(location=0) in vec3 aB;layout(location=1) in vec3 aP;layout(location=2) in vec3 aN;
layout(location=3) in vec3 aC;layout(location=4) in float aT;
uniform mat4 uVP;uniform vec4 uGroup;uniform vec2 uPivot;uniform float uStep,uRise;uniform vec2 uTop;
out vec3 vP;out vec3 vS;out vec3 vC;out float vT;
void main(){float g=aT>=0.?1.:aT<-1.5?uRise:smoothstep(0.,1.,(uRise-.1-distance(aB.xy,uTop)*.00018)/.5);
vP=vec3(uGroup.xy+(aB.xy-uPivot+aP.xy*g)*uGroup.w,uGroup.z+(aB.z*uStep+aP.z*g)*uGroup.w);vS=aN;vC=aC;vT=aT;
gl_Position=uVP*vec4(vP,1.);}`;
export const SOLID_D = `${HEAD}in float vT;${PACK}uniform float uTrail;void main(){if(vT>uTrail)discard;o=pack(gl_FragCoord.z);}`;
export const SOLID_F = `${HEAD}in vec3 vP;in vec3 vS;in vec3 vC;in float vT;${PUT}${LIGHT}${HAZE}${LIT}uniform float uTrail;
void main(){if(vT>uTrail)discard;vec3 v=normalize(uEye-vP),n=normalize(vS);if(dot(n,v)<0.)n=-n;
float s=lit(toSun(vP,n));vec3 c=vC*(uKey*max(dot(n,uL),0.)*s+ambient(n)*.9);
if(vT>=0.){c+=vC*.1;c+=uKey*.12*s*pow(max(dot(n,normalize(v+uL)),0.),40.);}
vec4 h=haze(vP);put(mix(c,h.rgb,h.a),1.);}`;

// ── Over the whole picture ──
export const FULL_V = `${HEAD}void main(){vec2 v=vec2((gl_VertexID<<1)&2,gl_VertexID&2);gl_Position=vec4(v*2.-1.,1.,1.);}`;
export const SKY_F = `${HEAD}${PUT}${SKY}uniform vec3 uL,uKey;uniform vec3 uCX,uCY,uCZ;uniform vec4 uView;uniform float uAlpha;
void main(){vec2 p=(gl_FragCoord.xy-uView.xy*.5)*uView.z;p.y-=uView.w;
vec3 d=normalize(uCZ+uCX*p.x+uCY*p.y);vec3 c=mix(sky(0.),uZenith,.45*smoothstep(0.,.45,d.z));float s=max(dot(d,uL),0.);
c+=uKey*(.1*pow(s,6.)+.16*pow(s,40.));put(c,uAlpha);}`;
/** Smooths the steps of a moving picture (where neighbours differ, it blurs along the edge) and grades it. uS: 1 / size. */
export const SMOOTH_F = `${HEAD}uniform sampler2D uA;uniform vec4 uS;out vec4 o;${GRADE}
float y(vec2 u){return dot(texture(uA,u),vec4(.3,.59,.11,.5));}
void main(){vec2 u=gl_FragCoord.xy*uS.xy,e=uS.zw*.5;vec4 m=texture(uA,u);
float a=y(u-e),b=y(u+vec2(e.x,-e.y)),c=y(u+vec2(-e.x,e.y)),d=y(u+e),hi=max(max(a,b),max(c,d)),lo=min(min(a,b),min(c,d));
if(hi-lo>.03){vec2 t=vec2(a+b-c-d,b+d-a-c);t=t/max(max(abs(t.x),abs(t.y)),1e-4)*uS.zw;
m=mix(m,(texture(uA,u+t*.5)+texture(uA,u-t*.5))*.3+(texture(uA,u+t*1.5)+texture(uA,u-t*1.5))*.2,clamp((hi-lo)*8.,0.,.9));}
vec3 l=m.rgb/max(m.a,1e-4);o=grade(l*l*2.,m.a);}`;
export const ADD_F = `${HEAD}uniform sampler2D uA;out vec4 o;
void main(){vec4 t=texelFetch(uA,ivec2(gl_FragCoord.xy),0);vec3 c=t.rgb/max(t.a,1e-4);o=vec4(c*c*2.*t.a,t.a);}`;
/** uS: 1 / size, 1 / renderings */
export const GRADE_F = `${HEAD}uniform sampler2D uA;out vec4 o;${GRADE}uniform vec4 uS;
void main(){vec4 t=texture(uA,gl_FragCoord.xy*uS.xy)*uS.z;o=grade(t.rgb/max(t.a,1e-4),t.a);}`;
