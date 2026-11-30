"""Apply mechanical UI API backports to the staged desktop library source."""
from pathlib import Path
import re
import sys

path = Path(sys.argv[1])
source = path.read_text()
for modern, legacy in {
    ".focusable().focused($desktopFocused)": "",
    ".focusEffectDisabled()": "",
    ".contentTransition(.symbolEffect(.replace))": "",
    ".onKeyPress(": ".montereyKey(",
    ".scrollIndicators(.hidden)": "",
    "ContentUnavailableView(": "MontereyEmptyState(",
    ".scrollTargetLayout()": "",
    ".scrollClipDisabled(false)": "",
    ".scrollPosition(id: Binding(get: { anchor }, set: { if !updatingSelection, let value = $0 { anchor = value } }), anchor: .top)": "",
    "ViewThatFits(in: .horizontal) {\n            pageRow(compact: false)\n            pageRow(compact: true)\n        }": "pageRow(compact: windowWidth < 1150)",
}.items():
    source = source.replace(modern, legacy)
source = re.sub(r"\.onChange\(of:([^\n]+?\) \{ \w+, \w+ in)", r".montereyChange(of:\1", source)
def sleep(match):
    factor = "1_000_000" if match[1] == "milliseconds" else "1_000_000_000"
    return f"Task.sleep(nanoseconds: UInt64(Double({match[2]}) * {factor}))"
source = re.sub(r"Task.sleep\(for: \.(milliseconds|seconds)\(([^()]+)\)\)", sleep, source)
path.write_text(source)
