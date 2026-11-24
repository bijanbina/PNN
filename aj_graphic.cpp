#include "aj_graphic.h"

#include <QCoreApplication>
#include <QDebug>
#include <QDir>
#include <QEvent>
#include <QProcess>
#include <QQmlApplicationEngine>
#include <QSGRendererInterface>
#include <QTimer>
#include <cstdlib>
#include <qt_windows.h>
#include <shellapi.h>

namespace {

const char retryOption[] = "--aj-graphics-retry";
constexpr int firstFrameTimeoutMs = 10000;

struct GraphicsStartup
{
    QStringList arguments;
    QString directory;
    QString previousFailure;
    bool restoreBasicRenderLoop = false;
    bool retried = false;
    bool handledFailure = false;
};

GraphicsStartup startup;

bool waitForPreviousProcess(DWORD pid)
{
    HANDLE process = OpenProcess(SYNCHRONIZE, FALSE, pid);
    if( !process )
        return GetLastError() == ERROR_INVALID_PARAMETER;

    const DWORD result = WaitForSingleObject(process, 10000);
    CloseHandle(process);
    return result == WAIT_OBJECT_0;
}

} // namespace

bool AJGraphic::init(int &argc, char **argv)
{
    startup.directory = QDir::currentPath();

#if QT_VERSION >= QT_VERSION_CHECK(5, 14, 0) && QT_VERSION < QT_VERSION_CHECK(6, 0, 0)
    // The basic OpenGL loop can dereference a null context after reporting creation failure.
    if( qgetenv("QSG_RENDER_LOOP") == "basic" && qEnvironmentVariableIntValue("QSG_RHI") == 0 )
        startup.restoreBasicRenderLoop = qputenv("QSG_RENDER_LOOP", "windows");
#endif

    // Qt consumes its own command-line options during application construction.
    int count = 0;
    LPWSTR *arguments = CommandLineToArgvW(GetCommandLineW(), &count);
    if( arguments )
    {
        for( int i = 1; i < count; ++i )
            startup.arguments.append(QString::fromWCharArray(arguments[i]));
        LocalFree(arguments);
    }

    const int retryIndex = startup.arguments.size() - 3;
    if( argc < 4 || retryIndex < 0 || startup.arguments.at(retryIndex) != QLatin1String(retryOption) )
        return true;

    const QString retry = startup.arguments.at(retryIndex + 1);
    const int separator = retry.indexOf(QLatin1Char(':'));
    bool validPid = false;
    const DWORD pid = retry.left(separator).toULong(&validPid);
    const QString backend = retry.mid(separator + 1);
    if( separator < 0 || !validPid || pid == 0 || (backend != QStringLiteral("software") &&
                                                    backend != QStringLiteral("default")) )
    {
        qCritical("Invalid graphics retry arguments.");
        return false;
    }

    startup.previousFailure = startup.arguments.takeLast();
    startup.arguments.removeLast();
    startup.arguments.removeLast();
    argc -= 3;
    argv[argc] = nullptr;

    if( !waitForPreviousProcess(pid) )
    {
        qCritical("Could not wait for the previous graphics attempt to exit.");
        return false;
    }

    startup.retried = true;
    if( backend == QStringLiteral("software") )
        QQuickWindow::setSceneGraphBackend(QSGRendererInterface::Software);
    else
    {
        qunsetenv("QT_QUICK_BACKEND");
        qunsetenv("QMLSCENE_DEVICE");
        if( qgetenv("QT_OPENGL") == "software" )
        {
            qunsetenv("QT_OPENGL");
            qunsetenv("QT_OPENGL_DLL");
        }
    }
    return true;
}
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
