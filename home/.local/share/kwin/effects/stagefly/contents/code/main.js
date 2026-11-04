/*
    Squash + Stage Manager

    KDE's Squash minimize effect (windows squash into and out of their task manager
    icon), plus one addition for the Stage Manager script: a window restored by
    clicking its tile in the strip grows out of that tile instead of the dock.

    The script and this effect can't talk to each other, so a restore counts as coming
    from the strip when it happens while the pointer is over the strip (the left
    STRIP_WIDTH pixels of the window's screen): that's where the click was. The tile
    sits under the pointer, so the window starts as a tile-sized card there.

    Squash: SPDX-FileCopyrightText: 2018 Vlad Zahorodnii <vlad.zahorodnii@kde.org>
    SPDX-License-Identifier: GPL-2.0-or-later
*/

"use strict";

// Stage Manager strip geometry (stage-manager-glass/contents/ui/main.qml)
const STRIP_WIDTH = 190;
const TILE_WIDTH = 150;
const TILE_HEIGHT = 96;
const TILE_LEFT = (STRIP_WIDTH - TILE_WIDTH) / 2;

var stageFly = {
    duration: animationTime(250),
    flyDuration: animationTime(460),
    loadConfig: function () {
        stageFly.duration = animationTime(250);
        stageFly.flyDuration = animationTime(460);
    },

    // the tile the window is coming out of, or null when the restore came from elsewhere
    stripTile: function (window) {
        const cursor = effects.cursorPos;
        const screen = window.screen && window.screen.geometry;
        const left = screen ? screen.x : 0;
        if (cursor.x < left || cursor.x > left + STRIP_WIDTH) {
            return null;
        }
        if (screen && (cursor.y < screen.y || cursor.y > screen.y + screen.height)) {
            return null;
        }
        return {
            x: left + TILE_LEFT,
            y: cursor.y - TILE_HEIGHT / 2,
            width: TILE_WIDTH,
            height: TILE_HEIGHT
        };
    },

    // a minimize or unminimize between the window and `rect`; forward = growing out of it
    animateBetween: function (window, rect, forward, curve, duration) {
        const windowRect = window.geometry;
        const away = {
            value1: rect.x - windowRect.x - (windowRect.width - rect.width) / 2,
            value2: rect.y - windowRect.y - (windowRect.height - rect.height) / 2
        };
        const home = { value1: 0.0, value2: 0.0 };
        const small = { value1: rect.width, value2: rect.height };
        const full = { value1: windowRect.width, value2: windowRect.height };
        return animate({
            window: window,
            curve: curve,
            duration: duration,
            keepAlive: false,
            animations: [
                { type: Effect.Size, from: forward ? small : full, to: forward ? full : small },
                { type: Effect.Translation, from: forward ? away : home, to: forward ? home : away },
                { type: Effect.Opacity, from: forward ? 0.0 : 1.0, to: forward ? 1.0 : 0.0 }
            ]
        });
    },

    slotWindowMinimized: function (window) {
        if (effects.hasActiveFullScreenEffect) {
            return;
        }
        window.setData(Effect.WindowForceBlurRole, true);

        // If the window doesn't have an icon in the task manager, don't animate it.
        const iconRect = window.iconGeometry;
        if (iconRect.width == 0 || iconRect.height == 0) {
            return;
        }
        if (window.unminimizeAnimation) {
            if (redirect(window.unminimizeAnimation, Effect.Backward)) {
                return;
            }
            cancel(window.unminimizeAnimation);
            delete window.unminimizeAnimation;
        }
        if (window.minimizeAnimation) {
            if (redirect(window.minimizeAnimation, Effect.Forward)) {
                return;
            }
            cancel(window.minimizeAnimation);
        }
        window.minimizeAnimation = stageFly.animateBetween(window, iconRect, false,
                                                           QEasingCurve.InCubic, stageFly.duration);
    },

    slotWindowUnminimized: function (window) {
        if (effects.hasActiveFullScreenEffect) {
            return;
        }
        window.setData(Effect.WindowForceBlurRole, true);

        const tile = stageFly.stripTile(window);
        const iconRect = window.iconGeometry;
        if (!tile && (iconRect.width == 0 || iconRect.height == 0)) {
            return;
        }
        if (window.minimizeAnimation) {
            // from the strip it always starts fresh at the tile
            if (!tile && redirect(window.minimizeAnimation, Effect.Backward)) {
                return;
            }
            cancel(window.minimizeAnimation);
            delete window.minimizeAnimation;
        }
        if (window.unminimizeAnimation) {
            if (!tile && redirect(window.unminimizeAnimation, Effect.Forward)) {
                return;
            }
            cancel(window.unminimizeAnimation);
        }
        window.unminimizeAnimation = tile
            ? stageFly.animateBetween(window, tile, true, QEasingCurve.OutQuint, stageFly.flyDuration)
            : stageFly.animateBetween(window, iconRect, true, QEasingCurve.OutCubic, stageFly.duration);
    },

    slotWindowAdded: function (window) {
        window.minimizedChanged.connect(() => {
            if (window.minimized) {
                stageFly.slotWindowMinimized(window);
            } else {
                stageFly.slotWindowUnminimized(window);
            }
        });
    },
    restoreForceBlurState: function (window) {
        window.setData(Effect.WindowForceBlurRole, null);
    },
    init: function () {
        effect.configChanged.connect(stageFly.loadConfig);
        effect.animationEnded.connect(stageFly.restoreForceBlurState);
        effects.windowAdded.connect(stageFly.slotWindowAdded);
        for (const window of effects.stackingOrder) {
            stageFly.slotWindowAdded(window);
        }
    }
};

stageFly.init();
