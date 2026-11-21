#ifndef AJ_GRAPHIC_H
#define AJ_GRAPHIC_H

#include <qt_windows.h>
#include <GL/gl.h>

class AJGraphic
{
public:
    static void init();

private:
    static int loadOpenGLApi();
    static int canCreateContext(HDC dc);
    static int swOpenGLAvailable();

    static HMODULE sw_lib;
};

#endif // AJ_GRAPHIC_H
