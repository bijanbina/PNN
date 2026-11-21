#include "aj_graphic.h"

#include <QByteArray>
#include <QDebug>
#include <cstdlib>

HMODULE AJGraphic::sw_lib = NULL;

int   (WINAPI *gl_choosePixelFormat)(HDC, const PIXELFORMATDESCRIPTOR *);
BOOL  (WINAPI *gl_setPixelFormat)(HDC, int, const PIXELFORMATDESCRIPTOR *);
HGLRC (WINAPI *gl_createContext)(HDC);
BOOL  (WINAPI *gl_makeCurrent)(HDC, HGLRC);
BOOL  (WINAPI *gl_deleteContext)(HGLRC);
const GLubyte *(APIENTRY *gl_getString)(GLenum);

int AJGraphic::loadOpenGLApi()
{
    // Use the software DLL's WGL functions so the probe stays independent
    // of Qt's cached renderer.
    gl_choosePixelFormat = (decltype(gl_choosePixelFormat))
        GetProcAddress(sw_lib, "wglChoosePixelFormat");
    gl_setPixelFormat = (decltype(gl_setPixelFormat))
        GetProcAddress(sw_lib, "wglSetPixelFormat");
    gl_createContext = (decltype(gl_createContext))
        GetProcAddress(sw_lib, "wglCreateContext");
    gl_makeCurrent = (decltype(gl_makeCurrent))
        GetProcAddress(sw_lib, "wglMakeCurrent");
    gl_deleteContext = (decltype(gl_deleteContext))
        GetProcAddress(sw_lib, "wglDeleteContext");
    gl_getString = (decltype(gl_getString))
        GetProcAddress(sw_lib, "glGetString");
    return gl_choosePixelFormat && gl_setPixelFormat && gl_createContext &&
           gl_makeCurrent && gl_deleteContext && gl_getString;
}

int AJGraphic::canCreateContext(HDC dc)
{
    // Request the same alpha, depth, stencil and double buffering as the QML overlays.
    PIXELFORMATDESCRIPTOR format = {};
    format.nSize = sizeof(format);
    format.nVersion = 1;
    format.dwFlags = PFD_DRAW_TO_WINDOW | PFD_SUPPORT_OPENGL | PFD_DOUBLEBUFFER;
    format.iPixelType = PFD_TYPE_RGBA;
    format.cColorBits = 24;
    format.cAlphaBits = 8;
    format.cDepthBits = 24;
    format.cStencilBits = 8;
    int pixel_format = gl_choosePixelFormat(dc, &format);
    if( !pixel_format || !gl_setPixelFormat(dc, pixel_format, &format) )
    {
        return 0;
    }

    HGLRC context = gl_createContext(dc);
    if( !context )
    {
        return 0;
    }

    int usable = 0;
    if( gl_makeCurrent(dc, context) )
    {
        QString version = (const char*)gl_getString(GL_VERSION);
        if( version.section('.', 0, 0).toInt()>=2 )
        {
            usable = 1;
        }
        gl_makeCurrent(NULL, NULL);
    }

    gl_deleteContext(context);
    return usable;
}

int AJGraphic::swOpenGLAvailable()
{
    WNDCLASSW windowClass = {};
    windowClass.style = CS_OWNDC;
    windowClass.lpfnWndProc = DefWindowProcW;
    windowClass.hInstance = GetModuleHandleW(NULL);
    windowClass.lpszClassName = L"AJGraphicOpenGLProbe";
    RegisterClassW(&windowClass);

    // create a test window to check if SW open GL is available
    HWND window = CreateWindowExW(0, windowClass.lpszClassName, L"", WS_POPUP,
                                  0, 0, 1, 1, NULL, NULL,
                                  windowClass.hInstance, NULL);

    HDC dc = NULL;
    if( window )
    {
        dc = GetDC(window);
    }

    int usable = dc && canCreateContext(dc);
    if( dc )
    {
        ReleaseDC(window, dc);
    }

    if( window )
    {
        DestroyWindow(window);
    }

    UnregisterClassW(windowClass.lpszClassName,
                     windowClass.hInstance);
    return usable;
}

void AJGraphic::init()
{
    QByteArray sw_dll = qgetenv("QT_OPENGL_DLL").toLower();
    if( sw_dll.isEmpty() )
    {
        sw_dll = "opengl32sw.dll";
    }

    sw_lib = LoadLibraryA(sw_dll.constData());
    if( sw_lib && loadOpenGLApi() && swOpenGLAvailable() )
    {
        qputenv("QT_OPENGL", "software");
        qputenv("QSG_RENDER_LOOP", "basic");
    }
    else
    {
        qWarning("Software OpenGL probe failed. Using desktop OpenGL.");
        qputenv("QT_OPENGL"    , "desktop");
        qputenv("QT_OPENGL_DLL", "opengl32.dll");
    }

    if( sw_lib )
    {
        FreeLibrary(sw_lib);
    }
}
