# Actionmode

The actionmode works like the hintmode, but is kind of different.
Within the hintmode we look at the AXUiElements which the User can actively see on the screen.
We do not look in menus to find hidden actions.

Actionmode on the other hand does exactly this. It looks for litteraly ever possible action you could execute.
You start action mode and you get a Input and a dropdown menu like raycast or spotlight. Responsive, liquid glass and especially fast.
We look concurrent through literally every AXUi Action - Concurrent. 
We provide a customizable mod + key within the settings to trigger the action menu. The user can then fuzzy find for his action, like new file in XCode for example and selects it from within the dropdown menu. 
He executes it with enter and we  perform(action: kAXPressAction as CFString) on the xUIElement with the title.
In the dropdown menu we show under the title a description what the action does - if available.
