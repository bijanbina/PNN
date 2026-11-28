#ifndef AJ_GRAPHIC_H
#define AJ_GRAPHIC_H

#include <QQuickWindow>
#include <QQmlApplicationEngine>

#define AJ_GRAPHICS_REG "HKCU\\Software\\WBT\\%1\\GraphicsRetry"

class AJGraphic : public QObject
{
    Q_OBJECT

public:
    static void init();
    static void watch(QQmlApplicationEngine *engine);

private slots:
    void windowCreated(QObject *object);
    void sceneGraphFailed(QQuickWindow::SceneGraphError error,
                          const QString &message);
};

#endif // AJ_GRAPHIC_H
