pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

// Данные для поверхности kbm: контракт и бинды всех ригов.
//
// Разметка не разбирает lua и не знает, где лежат риги: и то и другое
// приезжает готовым из bin/rigbinds-dump и bin/kbm. Граница между логикой и
// визуалом проходит по JSON.
Singleton {
    id: root

    readonly property string home: Quickshell.env("HOME")
    readonly property string bin: home + "/.config/hypr-shared/bin/"

    // rigs[i] = { name, binds: [{ keys, dispatcher, action, source, owner }] }
    property var rigs: []
    property var contract: []
    property string error: ""

    // Строки таблицы: комба и что она делает в каждом риге.
    //
    // Метка считается ЗДЕСЬ, а не в разметке: она и есть ответ на вопрос
    // «переучиваться ли», ради которого поверхность существует.
    //   "="  — одно и то же
    //   "≠"  — комба есть у обоих, действия разные
    //   "·"  — есть только у одного рига
    readonly property var rows: {
        const byKeys = ({});
        for (const rig of root.rigs) {
            for (const b of rig.binds) {
                if (!byKeys[b.keys])
                    byKeys[b.keys] = ({ keys: b.keys, per: ({}) });
                byKeys[b.keys].per[rig.name] = b;
            }
        }

        const out = [];
        for (const keys of Object.keys(byKeys).sort()) {
            const row = byKeys[keys];
            let first = null, differs = false, everywhere = true;
            for (const rig of root.rigs) {
                const b = row.per[rig.name];
                if (!b) everywhere = false;
                else if (first === null) first = b.dispatcher;
                else if (b.dispatcher !== first) differs = true;
            }
            row.mark = !everywhere ? "·" : (differs ? "≠" : "=");

            // Контрактное действие можно перебиндить: комба живёт в
            // contract.conf, файле самой свистелки. Риговый бинд — нет, его
            // источник у рига, и у вендоренного шелла он в сабмодуле.
            row.action = null;
            for (const rig of root.rigs) {
                const b = row.per[rig.name];
                if (b && b.source === "contract" && b.action) { row.action = b.action; break; }
            }
            row.rebindable = row.action !== null;
            out.push(row);
        }
        return out;
    }

    readonly property int divergent: {
        let n = 0;
        for (const r of root.rows) if (r.mark === "≠") n++;
        return n;
    }

    function reload() {
        root.rigs = [];
        rigListProc.running = true;
    }

    Component.onCompleted: root.reload()

    // Список ригов — из реестра, именами. Где они лежат, поверхность не знает.
    //
    // Спрашиваем командой, а не парсим rigs.conf своими sed+awk: это была
    // вторая реализация формата реестра и второй путь к нему — вписанный
    // ~/rigger/rigs.conf, который умер вместе с переездом репы.
    Process {
        id: rigListProc
        command: [root.bin + "rig-active", "--list"]
        stdout: StdioCollector {
            onStreamFinished: {
                const names = this.text.trim().split("\n").filter(n => n.length > 0);
                for (const name of names)
                    dumpComponent.createObject(root, { rig: name });
            }
        }
    }

    // По процессу на риг: набор неактивного рига читается тем же путём, что
    // активного, поэтому отдельной ветки для него нет.
    Component {
        id: dumpComponent
        Process {
            required property string rig
            command: [root.bin + "rigbinds-dump", rig]
            running: true
            stdout: StdioCollector {
                onStreamFinished: {
                    try {
                        const data = JSON.parse(this.text);
                        const next = root.rigs.slice();
                        next.push({ name: data.rig, binds: data.binds });
                        // Порядок ригов держим стабильным: иначе колонки
                        // прыгают между перезагрузками по прихоти планировщика.
                        next.sort((a, b) => a.name.localeCompare(b.name));
                        root.rigs = next;
                    } catch (e) {
                        root.error = "не разобрал вывод rigbinds-dump: " + e;
                    }
                }
            }
        }
    }
}
