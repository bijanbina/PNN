#ifndef AJ_GRAPHIC_H
#define AJ_GRAPHIC_H

#include <QHash>
#include <QQuickWindow>
#include <QQmlApplicationEngine>
#include <QTimer>

class AJGraphic : public QObject
{
    Q_OBJECT

public:
    static bool init(int &argc, char **argv);
    static void watch(QQmlApplicationEngine *engine);

protected:
    bool eventFilter(QObject *object, QEvent *event) override;

private slots:
    void windowCreated(QObject *object);
    void windowDestroyed(QObject *object);
    void opacityChanged();
    void frameSwapped();
    void firstFrameTimeout();
    void sceneGraphFailed(QQuickWindow::SceneGraphError error, const QString &message);
    void exitAfterFailure();

private:
    explicit AJGraphic(QObject *parent);
    void updateFrameTimer(QQuickWindow *window);
    void failed(QQuickWindow *window, const QString &reason);

    QHash<QObject *, QTimer *> frameTimers;
    int exitCode;
};

#endif // AJ_GRAPHIC_H
