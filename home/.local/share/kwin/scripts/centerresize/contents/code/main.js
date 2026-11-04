// KWin only resizes left/right when a resize starts in the middle third of a window.
// When that happens, take over: keep the top-left corner fixed and follow the mouse
// on both axes, like dragging the bottom-right corner.

const active = new Map();   // window -> { cursor, geometry }

function onStart(window) {
    if (!window.resize) return;
    const c = workspace.cursorPos;
    const g = window.frameGeometry;
    const rx = (c.x - g.x) / g.width;
    const ry = (c.y - g.y) / g.height;
    if (rx < 1 / 3 || rx >= 2 / 3 || ry < 1 / 3 || ry >= 2 / 3) return;
    active.set(window, { cx: c.x, cy: c.y, x: g.x, y: g.y, w: g.width, h: g.height });
}

function onStep(window) {
    const s = active.get(window);
    if (!s) return;
    const c = workspace.cursorPos;
    const min = window.minSize;
    const width = Math.max(min.width || 100, s.w + (c.x - s.cx));
    const height = Math.max(min.height || 60, s.h + (c.y - s.cy));
    const g = window.frameGeometry;
    if (g.x !== s.x || g.y !== s.y || g.width !== width || g.height !== height) {
        window.frameGeometry = { x: s.x, y: s.y, width: width, height: height };
    }
}

function onFinish(window) {
    onStep(window);
    active.delete(window);
}

function watch(window) {
    window.interactiveMoveResizeStarted.connect(() => onStart(window));
    window.interactiveMoveResizeStepped.connect(() => onStep(window));
    window.interactiveMoveResizeFinished.connect(() => onFinish(window));
}

workspace.windowList().forEach(watch);
workspace.windowAdded.connect(watch);
