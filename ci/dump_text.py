"""Print every accessibility node's text/label with its bounds."""
import sys
import xml.etree.ElementTree as ET

for node in ET.parse(sys.argv[1]).iter('node'):
    text = (node.get('text') or '').strip()
    label = (node.get('content-desc') or '').strip()
    if text or label:
        print(f'{node.get("bounds")}  {text or label}')
