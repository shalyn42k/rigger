.pragma library

// The colours of a rig, as pure functions: what a palette JSON says, which
// accent a wallpaper gives, and the other tokens derived from those.

var tokenKeys = [
    "surface", "surfaceContainer", "surfaceContainerLow",
    "onSurface", "onSurfaceVariant", "primary",
    "secondaryContainer", "onSecondaryContainer",
    "outline", "outlineVariant", "errorContainer", "onErrorContainer"
];

// What the overlay draws itself with when nothing is known about the rig. Its
// lightness and saturation steps are also those of a derived palette.
var fallback = {
    surface: "#0a0f0f",
    surfaceContainer: "#131b1a",
    surfaceContainerLow: "#0e1514",
    onSurface: "#dce8e6",
    onSurfaceVariant: "#a2adac",
    primary: "#9bd0cc",
    secondaryContainer: "#27403e",
    onSecondaryContainer: "#a9c5c2",
    outline: "#6d7876",
    outlineVariant: "#3f4a49",
    errorContainer: "#871f21",
    onErrorContainer: "#ff9993"
};

// Catppuccin's name for each of our tokens, matched by meaning: base is darker
// than mantle, which is darker than surface0; text and subtext0 are the main
// and the muted text.
var catppuccin = {
    surface: "base", surfaceContainer: "surface0", surfaceContainerLow: "mantle",
    onSurface: "text", onSurfaceVariant: "subtext0", primary: "blue",
    secondaryContainer: "surface1", onSecondaryContainer: "subtext1",
    outline: "overlay0", outlineVariant: "surface2",
    errorContainer: "red", onErrorContainer: "maroon"
};

// "#rrggbb" for six hex digits with or without the hash, "" for anything else.
function hexValue(v) {
    if (typeof v !== "string" || !/^#?[0-9a-fA-F]{6}$/.test(v))
        return "";
    return v.charAt(0) === "#" ? v : "#" + v;
}

// The tokens a palette JSON has, or null when its names are not recognised.
// They are material's (primary, surface, …) or catppuccin's (blue, base, …),
// at the top level or under "colours" / "colors".
function recognise(text) {
    var json;
    try {
        json = JSON.parse(text);
    } catch (e) {
        return null;
    }
    if (!json || typeof json !== "object")
        return null;
    var places = [json, json.colours, json.colors];
    var kinds = [null, catppuccin];
    for (var k = 0; k < kinds.length; k++) {
        var names = kinds[k];
        for (var i = 0; i < places.length; i++) {
            var place = places[i];
            if (!place || typeof place !== "object")
                continue;
            var name = function (token) { return names ? names[token] : token; };
            if (!hexValue(place[name("primary")]) || !hexValue(place[name("surface")]))
                continue;
            var found = {};
            for (var t = 0; t < tokenKeys.length; t++) {
                var value = hexValue(place[name(tokenKeys[t])]);
                if (value)
                    found[tokenKeys[t]] = value;
            }
            return found;
        }
    }
    return null;
}

// {r, g, b} in 0..1, of "#rrggbb" or of a QML color.
function rgb(c) {
    if (typeof c === "string")
        return { r: parseInt(c.substr(1, 2), 16) / 255,
                 g: parseInt(c.substr(3, 2), 16) / 255,
                 b: parseInt(c.substr(5, 2), 16) / 255 };
    return { r: c.r, g: c.g, b: c.b };
}

// Hue (0..1), saturation and lightness, and the chroma: s * (1 - |2l - 1|).
function hsl(c) {
    var p = rgb(c);
    var max = Math.max(p.r, p.g, p.b), min = Math.min(p.r, p.g, p.b);
    var chroma = max - min, l = (max + min) / 2, h = 0;
    if (chroma > 0) {
        if (max === p.r)
            h = ((p.g - p.b) / chroma + 6) % 6;
        else if (max === p.g)
            h = (p.b - p.r) / chroma + 2;
        else
            h = (p.r - p.g) / chroma + 4;
    }
    var span = 1 - Math.abs(2 * l - 1);
    return { h: h / 6, s: span > 0 ? chroma / span : 0, l: l, chroma: chroma };
}

function hex(h, s, l) {
    var a = s * Math.min(l, 1 - l);
    var out = "#";
    [0, 8, 4].forEach(function (n) {
        var k = (n + h * 12) % 12;
        var v = l - a * Math.max(-1, Math.min(k - 3, 9 - k, 1));
        out += ("0" + Math.round(v * 255).toString(16)).slice(-2);
    });
    return out;
}

// Under this chroma a colour is grey, and no hue is made up for it.
var greyChroma = 0.05;

// The accent of a picture's colours: the one with the most chroma, its hue kept,
// saturation held to 0.25-0.6, lightness 0.72.
function chooseAccent(colours) {
    var best = null;
    for (var i = 0; i < colours.length; i++) {
        var c = hsl(colours[i]);
        if (!best || c.chroma > best.chroma)
            best = c;
    }
    if (!best || best.chroma < greyChroma)
        return hex(0, 0, 0.72);
    return hex(best.h, Math.max(0.25, Math.min(0.6, best.s)), 0.72);
}

function luminance(c) {
    var p = rgb(c);
    var f = function (v) { return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4); };
    return 0.2126 * f(p.r) + 0.7152 * f(p.g) + 0.0722 * f(p.b);
}

// Is this surface light enough that text on it has to be dark?
function isLight(c) {
    return luminance(c) > 0.18;
}

// The lowest contrast of a colour against these backgrounds.
function contrast(c, grounds) {
    var a = luminance(c);
    return Math.min.apply(null, grounds.map(function (g) {
        var b = luminance(g);
        return (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05);
    }));
}

// This colour if it can be read on these backgrounds, else the nearest lightness
// of its hue that can, "" when there is none.
function lift(c, grounds, min) {
    if (contrast(c, grounds) >= min)
        return c;
    var from = hsl(c);
    for (var step = 0.02; step <= 1; step += 0.02)
        for (var way = 1; way >= -1; way -= 2) {
            var l = Math.max(0, Math.min(1, from.l + way * step));
            var tried = hex(from.h, from.s, l);
            if (contrast(tried, grounds) >= min)
                return tried;
        }
    return "";
}

// The palette with what is drawn on its surfaces made readable: the switcher is
// the way back out of a rig, whatever colours the rig gives. Text needs 4.5:1,
// the accent 3:1 (marks, frames and one short title).
function readable(palette) {
    var out = Object.assign({}, palette);
    var lifted = function () {
        var grounds = [out.surface, out.surfaceContainer, out.surfaceContainerLow];
        var found = {
            onSurface: lift(out.onSurface, grounds, 4.5),
            onSurfaceVariant: lift(out.onSurfaceVariant, grounds, 4.5),
            primary: lift(out.primary, grounds.concat(out.secondaryContainer), 3),
            onSecondaryContainer: lift(out.onSecondaryContainer, [out.secondaryContainer], 4.5)
        };
        for (var key in found)
            if (!found[key])
                return false;
        Object.assign(out, found);
        return true;
    };
    if (!lifted()) {
        // Light and dark surfaces at once: nothing is readable on all of them.
        out.surfaceContainer = out.surfaceContainerLow = out.secondaryContainer = out.surface;
        lifted();
    }
    return out;
}

// Every token from an accent and, when one was read, a surface: the accent's hue
// at the fallback's saturation and lightness steps from the surface (downwards
// from a light one). The error pair is fixed.
function derive(primary, surface) {
    var accent = hsl(primary);
    var grey = accent.chroma < greyChroma;
    var base = hsl(fallback.surface).l;
    var from = surface ? hsl(surface).l : base;
    var direction = surface && isLight(surface) ? -1 : 1;
    var out = {};
    for (var i = 0; i < tokenKeys.length; i++) {
        var key = tokenKeys[i];
        var step = hsl(fallback[key]);
        var l = Math.max(0, Math.min(1, from + direction * (step.l - base)));
        out[key] = hex(accent.h, grey ? 0 : step.s, l);
    }
    out.primary = primary;
    if (surface)
        out.surface = surface;
    out.errorContainer = fallback.errorContainer;
    out.onErrorContainer = fallback.onErrorContainer;
    return out;
}

// What was recognised, with the missing tokens derived from its primary and
// surface, and readable.
function complete(found) {
    return readable(Object.assign(derive(found.primary, found.surface), found));
}

// A file URL with every part of the path encoded: a name may hold spaces, "#",
// "%" or any alphabet.
function fileUrl(path) {
    return "file://" + path.split("/").map(encodeURIComponent).join("/");
}
