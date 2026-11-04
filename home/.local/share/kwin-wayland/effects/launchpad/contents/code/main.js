"use strict";

// Animates the fullscreen Application Dashboard (kickerdash) like macOS Launchpad.
class LaunchpadEffect {
    constructor() {
        effects.windowAdded.connect(this.slotWindowAdded.bind(this));
        effects.windowClosed.connect(this.slotWindowClosed.bind(this));
    }

    static isLaunchpad(window) {
        if (window.windowClass != "plasmashell org.kde.plasmashell") {
            return false;
        }
        if (window.hasDecoration || window.dock || window.desktopWindow || window.popupWindow) {
            return false;
        }
        const screen = window.screen ? window.screen.geometry : null;
        const g = window.frameGeometry;
        return window.fullScreen || (screen && g.width >= screen.width && g.height >= screen.height);
    }

    slotWindowAdded(window) {
        if (!LaunchpadEffect.isLaunchpad(window) || !window.visible) {
            return;
        }
        if (window.launchpadOut) {
            cancel(window.launchpadOut);
            delete window.launchpadOut;
        }
        window.launchpadIn = animate({
            window: window,
            curve: QEasingCurve.OutQuint,
            duration: animationTime(320),
            animations: [
                { type: Effect.Scale, from: 1.1 },
                { type: Effect.Opacity, from: 0 }
            ]
        });
    }

    slotWindowClosed(window) {
        if (!LaunchpadEffect.isLaunchpad(window) || window.skipsCloseAnimation) {
            return;
        }
        if (window.launchpadIn) {
            cancel(window.launchpadIn);
            delete window.launchpadIn;
        }
        window.launchpadOut = animate({
            window: window,
            curve: QEasingCurve.InCubic,
            duration: animationTime(200),
            animations: [
                { type: Effect.Scale, to: 1.08 },
                { type: Effect.Opacity, to: 0 }
            ]
        });
    }
}

new LaunchpadEffect();
