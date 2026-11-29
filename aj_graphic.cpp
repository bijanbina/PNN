#include "aj_graphic.h"

#include <QCoreApplication>
#include <QDebug>
#include <QDir>
#include <QProcess>
#include <QSGRendererInterface>
#include <QSettings>
#include <cstdlib>
#include <qt_windows.h>

static QString working_dir;
static QString registry_path;
static bool    software_retry  = false;
static bool    failure_handled = false;

void waitForPreviousProcess(DWORD pid)
{
    HANDLE process = OpenProcess(SYNCHRONIZE, FALSE, pid);
    if( process==NULL )
    {
        return;
    }

    WaitForSingleObject(process, 10000);
    CloseHandle(process);
}

bool AJGraphic::init()
{
    working_dir   = QDir::currentPath();
    registry_path = QString(AJ_GRAPHICS_REG)
                    .arg(QCoreApplication::applicationName());

    QSettings settings(registry_path, QSettings::NativeFormat);
    DWORD pid = settings.value("Pending").toUInt();
    if( pid==0 )
        return true;

    settings.remove("Pending");
    settings.sync();
    if( settings.status() != QSettings::NoError )
    {
        qCritical("Could not clear the pending graphics retry from the registry.");
        return false;
    }

    waitForPreviousProcess(pid);

    software_retry = true;
    QQuickWindow::setSceneGraphBackend(QSGRendererInterface::Software);
    return true;
}

void AJGraphic::watch(QQmlApplicationEngine *engine)
{
    if( software_retry )
        qWarning("Retrying graphics initialization with the software renderer.");

    qRegisterMetaType<QQuickWindow::SceneGraphError>("QQuickWindow::SceneGraphError");
    auto *graphics = new AJGraphic;
    graphics->setParent(engine);
    connect(engine  , SIGNAL(objectCreated(QObject*,QUrl)),
            graphics, SLOT(windowCreated(QObject*)));
}

void AJGraphic::windowCreated(QObject *object)
{
    auto *window = qobject_cast<QQuickWindow *>(object);
    if( !window )
        return;

    connect(window, SIGNAL(sceneGraphError(QQuickWindow::SceneGraphError,QString)),
            this  , SLOT(sceneGraphFailed(QQuickWindow::SceneGraphError,QString)),
            Qt::QueuedConnection);
}

void AJGraphic::sceneGraphFailed(QQuickWindow::SceneGraphError,
                                 const QString &message)
{
    auto *window = qobject_cast<QQuickWindow *>(sender());
    if( !window || failure_handled || QCoreApplication::closingDown() )
        return;
    failure_handled = true;

    qWarning().noquote() << QString("Graphics initialization failed for %1: %2")
                            .arg(window->title(), message);
    if( software_retry )
    {
        qCritical("Graphics initialization failed after the software retry.");
        QCoreApplication::exit(EXIT_FAILURE);
        return;
    }

    QSettings settings(registry_path, QSettings::NativeFormat);
    settings.setValue("Pending", QCoreApplication::applicationPid());
    settings.sync();
    if( settings.status() != QSettings::NoError )
    {
        qCritical("Could not save the pending graphics retry to the registry.");
        QCoreApplication::exit(EXIT_FAILURE);
        return;
    }

    QProcess retry;
    retry.setProgram(QCoreApplication::applicationFilePath());
    retry.setWorkingDirectory(working_dir);
    if( retry.startDetached() )
    {
        QCoreApplication::exit(EXIT_SUCCESS);
        return;
    }

    qCritical().noquote() << "Could not start the graphics retry." << retry.errorString();
    settings.remove("Pending");
    settings.sync();
    QCoreApplication::exit(EXIT_FAILURE);
}
