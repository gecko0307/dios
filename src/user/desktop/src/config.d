module config;

__gshared uint desktopColor = 0x00203A5A;

enum uint iconSize = 48;

__gshared uint taskbarHeight = 48;
__gshared uint taskbarColor = 0x00161616;
__gshared uint taskbarHoverColor = 0x0080A0C0;

__gshared uint taskbarTaskColor = 0x00282828;
__gshared uint taskbarTaskHoverColor = 0x00163961;
__gshared uint taskbarTaskFocusedColor = 0x00353535;
__gshared uint taskbarTaskMinimizedColor = 0x00282828; //0x001E1E1E;
__gshared uint taskbarTaskUnderlineColor = 0x0080A0C0;
__gshared uint taskbarTaskUnderlineHeight = 3;
enum uint taskbarTitleMaxChars = 24;        // longest title shown on a task button; a longer one ends with "..."

__gshared uint menuWidth = 220;
__gshared int headerHeight = 28;
__gshared int rowHeight = 30;
__gshared uint menuBackground = 0x00161616;
__gshared uint menuHeader = 0x00304058;
__gshared uint menuBorder = 0x00353535; //0x0080A0C0;
__gshared uint menuText = 0x00FFFFFF;
__gshared uint menuHover = 0x00163961;
