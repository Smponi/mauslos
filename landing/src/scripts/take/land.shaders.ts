// Shaders of the paper landscape. Light and grade follow the launch film.
const HEAD = `#version 300 es
precision highp float;precision highp int;precision highp sampler2D;
`;

export const LAND_V = `${HEAD}
layout(location=0) in vec2 aP;layout(location=1) in float aK;layout(location=2) in vec2 aN;
layout(location=3) in float aW;layout(location=4) in vec2 aO;
uniform mat4 uVP;uniform vec4 uGroup;uniform vec2 uPivot;uniform float uStep;
out vec3 vP;out vec2 vN;out vec4 vI;
void main(){vP=vec3(uGroup.xy+(aP*.5-uPivot)*uGroup.w,uGroup.z+aK*uStep*uGroup.w);vN=aN;vI=vec4(aK,aW,aO);
gl_Position=uVP*vec4(vP,1.);}`;

export const SOLID_V = `${HEAD}
layout(location=0) in vec3 aB;layout(location=1) in vec3 aP;layout(location=2) in vec3 aN;
layout(location=3) in vec3 aC;layout(location=4) in float aT;
uniform mat4 uVP;uniform vec4 uGroup;uniform vec2 uPivot;uniform float uStep,uRise;uniform vec2 uTop;
out vec3 vP;out vec3 vS;out vec3 vC;out float vT;
void main(){float g=aT>=0.?1.:aT<-1.5?uRise:smoothstep(0.,1.,(uRise-.1-distance(aB.xy,uTop)*.00018)/.5);
vP=vec3(uGroup.xy+(aB.xy-uPivot+aP.xy*g)*uGroup.w,uGroup.z+(aB.z*uStep+aP.z*g)*uGroup.w);vS=aN;vC=aC;vT=aT;
gl_Position=uVP*vec4(vP,1.);}`;

const CLIP = `uniform vec4 uClip;uniform float uClipR;
bool cut(vec2 p){vec2 q=abs(p-uClip.xy)-uClip.zw+uClipR;return min(max(q.x,q.y),0.)+length(max(q,0.))>uClipR;}
`;
// Depth seen from the sun, packed into an ordinary colour texture. Depth textures would be shorter, but WebKit loses
// their contents when one frame draws several renderings.
const PACK = `out vec4 o;vec4 pack(float z){vec3 e=fract(z*vec3(1.,255.,65025.));return vec4(e-e.yzz*vec3(1./255.,1./255.,0.),1.);}
`;
export const LAND_D = `${HEAD}in vec3 vP;${PACK}${CLIP}void main(){if(cut(vP.xy))discard;o=pack(gl_FragCoord.z);}`;
export const SOLID_D = `${HEAD}in float vT;${PACK}uniform float uTrail;void main(){if(vT>uTrail)discard;o=pack(gl_FragCoord.z);}`;

const LIGHT = `out vec4 o;
uniform sampler2D uMap;uniform mat4 uSun;uniform vec3 uL,uEye,uKey,uSky,uBounce,uHorizon,uZenith;
uniform vec2 uAir,uSkyR,uJit;uniform float uTexel;
float lit(vec3 p,vec3 n){float s=clamp(1.-dot(n,uL),0.,1.);
vec4 q=uSun*vec4(p+n*uTexel*(.7+2.*s)+uL*uTexel*.8,1.);vec3 c=q.xyz*.5+.5;
if(any(lessThan(c,vec3(0.)))||any(greaterThan(c,vec3(1.))))return 1.;
// 3 × 3 texels, compared by hand
vec2 u=c.xy*vec2(textureSize(uMap,0))-1.+uJit,f=fract(u);ivec2 i=ivec2(floor(u));float a=0.;
vec3 wx=vec3(1.-f.x,1.,f.x),wy=vec3(1.-f.y,1.,f.y);
for(int y=0;y<3;y++)for(int x=0;x<3;x++)a+=wx[x]*wy[y]*step(c.z-.0004,dot(texelFetch(uMap,i+ivec2(x,y),0).rgb,vec3(1.,1./255.,1./65025.)));return a*.25;}
vec3 sky(float z){return mix(uHorizon,uZenith,smoothstep(uSkyR.x,uSkyR.y,z));}
vec3 shade(vec3 a,vec3 n,float ao,float s){
return a*(uKey*max(dot(n,uL),0.)*s+uSky*ao*(.55+.45*n.z)+uBounce*.3*ao*(.6-.4*n.z));}
vec3 air(vec3 c){vec3 d=vP-uEye;float t=length(d);
return mix(c,sky(max(0.,d.z/t)),1.-exp(-pow(max(0.,t-uAir.y)*uAir.x,1.35)));}
`;

export const LAND_F = `${HEAD}in vec3 vP;in vec2 vN;in vec4 vI;${LIGHT}${CLIP}uniform float uFlat;
void main(){if(cut(vP.xy))discard;float h=vI.x/34.;bool wall=vI.y>.002;
vec3 a=mix(vec3(.24,.38,.23),vec3(.45,.58,.33),smoothstep(.02,.22,h));
a=mix(a,vec3(.80,.70,.50),smoothstep(.22,.42,h));a=mix(a,vec3(.90,.83,.72),smoothstep(.42,.62,h));
a=mix(a,vec3(.96,.955,.94),smoothstep(.62,.8,h));
a*=1.-uFlat*(.05*step(1.,mod(vI.x,2.))+.2*smoothstep(.4,.75,h));
if(vI.x<.5)a=vec3(.27,.49,.60);
vec3 n=vec3(0.,0.,1.);float ao=vI.z;
if(wall){n=normalize(vec3(vN+1e-5,0.));a=mix(a,vec3(.97,.95,.90),.42);ao*=mix(1.,.62,vI.w);}
else{a*=1.+uFlat*clamp(dot(vN,vec2(-.55,.6))*1.15,-.42,.22);ao*=1.-.34*smoothstep(.55,1.,vI.w)*(1.-uFlat*.6);}
a=mix(a,a*a*1.12,uFlat*.35);
o=vec4(air(shade(a,n,mix(ao,1.,uFlat*.55),lit(vP,n))),1.);}`;

export const SOLID_F = `${HEAD}in vec3 vP;in vec3 vS;in vec3 vC;in float vT;${LIGHT}uniform float uTrail;
void main(){if(vT>uTrail)discard;vec3 v=normalize(uEye-vP),n=normalize(vS);if(dot(n,v)<0.)n=-n;
float s=lit(vP,n);vec3 c=shade(vC,n,.9,s);
if(vT>=0.){c+=vC*.1;c+=uKey*.12*s*pow(max(dot(n,normalize(v+uL)),0.),40.);}
o=vec4(air(c),1.);}`;

export const FULL_V = `${HEAD}void main(){vec2 v=vec2((gl_VertexID<<1)&2,gl_VertexID&2);gl_Position=vec4(v*2.-1.,1.,1.);}`;
export const SKY_F = `${HEAD}const vec3 vP=vec3(0.);${LIGHT}uniform vec3 uCX,uCY,uCZ;uniform vec4 uView;uniform float uAlpha;
void main(){vec2 p=(gl_FragCoord.xy-uView.xy*.5)*uView.z;p.y-=uView.w;
vec3 d=normalize(uCZ+uCX*p.x+uCY*p.y);vec3 c=mix(sky(0.),uZenith,.45*smoothstep(0.,.45,d.z));float s=max(dot(d,uL),0.);
c+=uKey*(.1*pow(s,6.)+.16*pow(s,40.));o=vec4(c,1.)*uAlpha;}`;
export const ADD_F = `${HEAD}uniform highp sampler2D uA;out vec4 o;void main(){o=texelFetch(uA,ivec2(gl_FragCoord.xy),0);}`;

// The grade: a soft shoulder for paper white, a touch of contrast, dithering against banding.
export const GRADE_F = `${HEAD}uniform highp sampler2D uA;uniform vec4 uS;out vec4 o;
void main(){vec4 t=texture(uA,gl_FragCoord.xy*uS.xy)*uS.z;float k=max(t.a,1e-4);vec3 c=t.rgb/k*1.03;
float l=dot(c,vec3(.2126,.7152,.0722));c=max(mix(vec3(l),c,1.06),0.);
vec3 x=max(c-.84,0.);c=mix(c,.84+.16*(1.-exp(-x/.17)),step(.84,c));
c=mix(c*12.92,1.055*pow(max(c,vec3(1e-6)),vec3(1./2.4))-.055,step(.0031308,c));c=mix(c,c*c*(3.-2.*c),.1);
float r=fract(52.9829189*fract(dot(gl_FragCoord.xy,vec2(.06711056,.00583715))));
o=vec4(clamp(c+(r-.5)/255.,0.,1.)*t.a,t.a);}`;
