// Launcher for the dynamic island QML. Exists so the QML can set an input
// region (clicks outside the island fall through) and so the window gets
// its own class instead of the generic "qml".
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickWindow>
#include <QRegion>
#include <QDir>

class IslandHelper : public QObject
{
    Q_OBJECT
public:
    using QObject::QObject;

    Q_INVOKABLE void setInputRect(QWindow *window, qreal x, qreal y, qreal w, qreal h)
    {
        if (window)
            window->setMask(QRegion(qFloor(x), qFloor(y), qCeil(w), qCeil(h)));
    }
};

int main(int argc, char *argv[])
{
    QGuiApplication app(argc, argv);
    QGuiApplication::setDesktopFileName(QStringLiteral("dynamic-island"));

    const QString qml = argc > 1 ? QString::fromLocal8Bit(argv[1])
                                 : QDir::homePath() + QStringLiteral("/.local/share/dynamic-island/main.qml");

    QQmlApplicationEngine engine;
    IslandHelper helper;
    engine.rootContext()->setContextProperty(QStringLiteral("islandHelper"), &helper);
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app, [] { QCoreApplication::exit(1); }, Qt::QueuedConnection);
    engine.load(QUrl::fromLocalFile(qml));
    return app.exec();
}

#include "main.moc"
