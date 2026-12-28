import Quickshell
import "palette.js" as Colours

ColorQuantizer {
    id: root
    signal picked(string accent)

    depth: 4
    rescaleSize: 64

    function read() {
        if (root.colors.length > 0)
            root.picked(String(Colours.chooseAccent(root.colors)));
    }
    onColorsChanged: root.read()
}
