import Quickshell
import "palette.js" as Colours

// The palette a wallpaper gives. In a file of its own, loaded by name: an older
// quickshell has no ColorQuantizer, and then only this file fails to load.
ColorQuantizer {
    id: root
    signal picked(var palette)

    depth: 4
    rescaleSize: 64

    // It changes more than once, and first to an empty list.
    function read() {
        if (root.colors.length > 0)
            root.picked(Colours.derive(Colours.chooseAccent(root.colors), ""));
    }
    onColorsChanged: root.read()
}
