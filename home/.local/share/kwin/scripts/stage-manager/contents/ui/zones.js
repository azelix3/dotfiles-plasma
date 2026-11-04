.pragma library

// Free space on screen for a window dropped at `point`, given the frames of the windows
// already on stage. Candidates are the rectangles on the grid of screen and window edges;
// the largest empty one under the pointer wins, else the largest empty one anywhere.
// A tall gap is split in half when the drop lands near its top or bottom, so a third
// window can share a side with the second. Returns null when nothing fits.
function freeZone(area, taken, point, minWidth, minHeight) {
    // snapped windows can overlap their neighbours by a pixel or two
    const slop = 8;
    // (Array.flatMap hangs in QML's JS engine, hence the plain loop)
    const xv = [], yv = [];
    for (let i = 0; i < taken.length; i++) {
        xv.push(taken[i].x, taken[i].x + taken[i].width);
        yv.push(taken[i].y, taken[i].y + taken[i].height);
    }
    const xs = edges(area.x, area.x + area.width, xv);
    const ys = edges(area.y, area.y + area.height, yv);

    let under = null, any = null;
    for (let i = 0; i < xs.length; i++) {
        for (let j = i + 1; j < xs.length; j++) {
            for (let k = 0; k < ys.length; k++) {
                for (let l = k + 1; l < ys.length; l++) {
                    const r = { x: xs[i], y: ys[k], width: xs[j] - xs[i], height: ys[l] - ys[k] };
                    if (r.width >= minWidth && r.height >= minHeight && !overlapsAny(r, taken, slop)) {
                        if (contains(r, point) && (!under || size(r) > size(under))) under = r;
                        if (!any || size(r) > size(any)) any = r;
                    }
                }
            }
        }
    }

    const zone = under || any;
    if (!zone || zone !== under || zone.height < area.height * 0.75 || zone.height / 2 < minHeight)
        return zone;
    const rel = (point.y - zone.y) / zone.height;
    if (rel < 0.3) return { x: zone.x, y: zone.y, width: zone.width, height: zone.height / 2 };
    if (rel > 0.7) return { x: zone.x, y: zone.y + zone.height / 2, width: zone.width, height: zone.height / 2 };
    return zone;
}

// The frame a window gets in `cell` with `gap` pixels of space around it, matching KWin's tile
// padding: the full gap along screen edges, half of it on each side of an edge shared with
// another window, so neighbours end up exactly `gap` apart.
function inset(area, cell, gap) {
    const near = (a, b) => Math.abs(a - b) <= 1;
    const left = near(cell.x, area.x) ? gap : gap / 2;
    const top = near(cell.y, area.y) ? gap : gap / 2;
    const right = near(cell.x + cell.width, area.x + area.width) ? gap : gap / 2;
    const bottom = near(cell.y + cell.height, area.y + area.height) ? gap : gap / 2;
    return { x: cell.x + left, y: cell.y + top, width: cell.width - left - right, height: cell.height - top - bottom };
}

// Index of the snap cell (KWin quick tile) to put a window in for `zone`, or -1. An exact fit
// wins; otherwise a cell in the same column that shares the zone's top or bottom edge, since
// KWin splits quarters at its own ratio rather than exactly in half.
function matchCell(cells, zone) {
    const tol = 3;
    const near = (a, b) => Math.abs(a - b) <= tol;
    for (let i = 0; i < cells.length; i++) {
        const c = cells[i];
        if (near(c.x, zone.x) && near(c.y, zone.y) && near(c.width, zone.width) && near(c.height, zone.height))
            return i;
    }
    for (let i = 0; i < cells.length; i++) {
        const c = cells[i];
        if (near(c.x, zone.x) && near(c.width, zone.width)
                && (near(c.y, zone.y) || near(c.y + c.height, zone.y + zone.height))
                && Math.abs(c.height - zone.height) < zone.height * 0.25)
            return i;
    }
    return -1;
}

function edges(lo, hi, values) {
    const inside = values.map(v => Math.min(hi, Math.max(lo, v)));
    return Array.from(new Set([lo, hi].concat(inside))).sort((a, b) => a - b);
}

function overlapsAny(r, taken, slop) {
    for (let i = 0; i < taken.length; i++) {
        if (overlaps(r, taken[i], slop)) return true;
    }
    return false;
}

function overlaps(a, b, slop) {
    const w = Math.min(a.x + a.width, b.x + b.width) - Math.max(a.x, b.x);
    const h = Math.min(a.y + a.height, b.y + b.height) - Math.max(a.y, b.y);
    return w > slop && h > slop;
}

function contains(r, p) {
    return p.x >= r.x && p.x < r.x + r.width && p.y >= r.y && p.y < r.y + r.height;
}

function size(r) {
    return r.width * r.height;
}
