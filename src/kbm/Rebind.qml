pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

// Перебиндинг: захват комбы с клавиатуры и запись через bin/kbm.
//
// Меняются ТОЛЬКО контрактные действия. Бинд рига править отсюда нельзя, и это
// не лень: у вендоренного шелла дефолты лежат в сабмодуле, который rig-update
// затирает через `checkout --force` — правка прожила бы до первого обновления
// рига. Строка, которую править нельзя, честно говорит почему.
Singleton {
    id: root

    readonly property string bin: Quickshell.env("HOME") + "/dotfiles/bin/"

    // Действие, чью комбу сейчас ждём. Пусто — захвата нет.
    property string capturing: ""
    property string status: ""
    property bool busy: false

    // Клавиши, которые сами по себе комбой не являются: ждать их бессмысленно,
    // иначе первое же нажатие Shift завершило бы захват.
    readonly property var modifierKeys: [
        Qt.Key_Shift, Qt.Key_Control, Qt.Key_Alt, Qt.Key_Meta,
        Qt.Key_Super_L, Qt.Key_Super_R, Qt.Key_AltGr, Qt.Key_CapsLock
    ]

    function start(action) {
        root.capturing = action;
        root.status = "";
    }

    function cancel() {
        root.capturing = "";
    }

    // Порядок модификаторов тот же, что у lib/combo.lua: SUPER, CTRL, ALT,
    // SHIFT. Разойдись он — одна и та же комба легла бы в две строки таблицы.
    function comboFrom(event) {
        const parts = [];
        if (event.modifiers & Qt.MetaModifier)    parts.push("SUPER");
        if (event.modifiers & Qt.ControlModifier) parts.push("CTRL");
        if (event.modifiers & Qt.AltModifier)     parts.push("ALT");
        if (event.modifiers & Qt.ShiftModifier)   parts.push("SHIFT");

        let key = event.text;
        // event.text даёт символ с учётом модификаторов: SHIFT+3 приходит как
        // "№" на кириллической раскладке. Для букв и цифр берём код клавиши,
        // он от раскладки не зависит.
        if (event.key >= Qt.Key_A && event.key <= Qt.Key_Z)
            key = String.fromCharCode(event.key);
        else if (event.key >= Qt.Key_0 && event.key <= Qt.Key_9)
            key = String.fromCharCode(event.key);
        else if (event.key >= Qt.Key_F1 && event.key <= Qt.Key_F12)
            key = "F" + (event.key - Qt.Key_F1 + 1);
        else if (event.key === Qt.Key_Space)  key = "space";
        else if (event.key === Qt.Key_Return) key = "RETURN";
        else if (event.key === Qt.Key_Tab)    key = "TAB";
        else if (event.key === Qt.Key_QuoteLeft) key = "grave";
        else if (key === "" ) return "";

        parts.push(key);
        return parts.join(" + ");
    }

    // Захват. Возвращает true, если событие поглощено.
    function handleKey(event) {
        if (root.capturing === "")
            return false;

        if (event.key === Qt.Key_Escape) {
            root.cancel();
            return true;
        }
        for (const m of root.modifierKeys)
            if (event.key === m) return true;

        const combo = root.comboFrom(event);
        if (combo === "")
            return true;

        root.apply(root.capturing, combo);
        root.capturing = "";
        return true;
    }

    function apply(action, combo) {
        root.busy = true;
        root.status = action + " → " + combo + "…";
        setProc.command = [root.bin + "kbm", "set", action, combo];
        setProc.running = true;
    }

    Process {
        id: setProc
        // Отказ приходит текстом на stderr: комба занята, действия нет, файл
        // стал бы нечитаемым. Показываем его как есть — он написан для человека.
        stderr: StdioCollector {
            onStreamFinished: {
                const text = this.text.trim();
                if (text !== "") root.status = text;
            }
        }
        onExited: exitCode => {
            if (exitCode !== 0) {
                root.busy = false;
                if (root.status.endsWith("…")) root.status = "не вышло";
                return;
            }
            // Применяем к живой сессии сразу: правка, которую надо
            // «не забыть применить», через раз остаётся неприменённой.
            applyProc.running = true;
        }
    }

    Process {
        id: applyProc
        command: [root.bin + "kbm", "apply"]
        onExited: exitCode => {
            root.busy = false;
            root.status = exitCode === 0 ? "готово" : "правка записана, но не применилась";
            // Перечитываем: таблица обязана показывать то, что в сессии.
            Binds.reload();
        }
    }
}
