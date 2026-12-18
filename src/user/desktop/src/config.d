/*
This is free and unencumbered software released into the public domain.

Anyone is free to copy, modify, publish, use, compile, sell, or
distribute this software, either in source code form or as a compiled
binary, for any purpose, commercial or non-commercial, and by any means.

In jurisdictions that recognize copyright laws, the author or authors
of this software dedicate any and all copyright interest in the software
to the public domain. We make this dedication for the benefit of the
public at large and to the detriment of our heirs and successors.
We intend this dedication to be an overt act of relinquishment in
perpetuity of all present and future rights to this software under
copyright law.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
IN NO EVENT SHALL THE AUTHORS BE LIABLE FOR ANY CLAIM, DAMAGES OR
OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE,
ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR
OTHER DEALINGS IN THE SOFTWARE.

For more information, please refer to <https://unlicense.org>
*/
module config;

// TODO: make a config file

/// How the picture is fitted to the screen.
enum WallpaperMode
{
    Stretch,    // the whole picture, scaled to the screen independently in x and y (distorts when the aspect differs)
    Cover,      // one scale for both axes, centered, the overflow is cropped (never distorts, never leaves gaps)
}

__gshared uint desktopColor = 0x00203A5A;
__gshared WallpaperMode wallpaperMode = WallpaperMode.Cover;

enum uint iconSize = 48;

__gshared uint taskbarHeight = 48;
__gshared uint taskbarColor = 0x00161616;
__gshared ubyte taskbarOpacity = 240;

__gshared uint taskbarIconHoverColor = 0x00163961;

__gshared uint taskbarTaskGap = 16;
__gshared uint taskbarTaskColor = 0x00282828;
__gshared uint taskbarTaskHoverColor = 0x00163961;
__gshared uint taskbarTaskFocusedColor = 0x00353535;
__gshared uint taskbarTaskMinimizedColor = 0x00282828;
__gshared uint taskbarTaskUnderlineColor = 0x0080A0C0;
__gshared uint taskbarTaskUnderlineHeight = 3;

enum uint taskbarTitleMaxChars = 26; // longest title shown on a task button; a longer one ends with "..."

enum int taskbarClockWidth = 112;

// The Saturn menu (menu.d)
__gshared uint menuWidth = 440;
__gshared ubyte menuOpacity = 240;
__gshared ulong menuFadeInMs = 120;         // the menu fades in when it opens
__gshared ulong menuConfirmMs = 3000;       // how long "Confirm?" waits for the second click on Restart / Shut down

__gshared uint menuBackground = 0x00161616;
__gshared uint menuPanel = 0x001D1D1D;      // the footer
__gshared uint menuField = 0x00101010;      // the search field
__gshared uint menuBorder = 0x00353535;
__gshared uint menuText = 0x00FFFFFF;
__gshared uint menuDim = 0x008C919A;        // secondary text, placeholder
__gshared uint menuAccent = 0x0080A0C0;     // focus ring, selected tile underline (same as the taskbar underline)
__gshared uint menuHover = 0x00163961;      // selected tile
__gshared uint menuTileHover = 0x00262D38;  // tile under the pointer
__gshared uint menuHeader = 0x001E2D48;     // header gradient: left ...
__gshared uint menuHeaderEnd = 0x0035255E;  // ... to right
__gshared uint menuDanger = 0x00B03A3A;     // "Confirm?"
__gshared uint menuDangerHover = 0x00703030;

__gshared uint toastDurationMs = 4000;
__gshared uint toastMaxWidth = 360;
__gshared uint toastHeight = 84;
__gshared uint toastColor = 0x001B2530;
__gshared ubyte toastOpacity = 240;

__gshared ulong toastFadeInDurationMs = 150;
__gshared ulong toastFadeOutDurationMs = 240;
