import sys
import xml.etree.ElementTree as ElementTree

SVG = "{http://www.w3.org/2000/svg}"


def shapes(root):
    for element in root.iter():
        if element.tag == SVG + "text":
            x, y, size = (float(element.get(key)) for key in ("x", "y", "font-size"))
            width = 0.6 * size * len(element.text)
            if element.get("text-anchor") == "middle":
                x -= width / 2
            yield True, f"text {element.text!r}", (x, y - 0.8 * size, x + width, y + 0.25 * size)
        elif element.tag == SVG + "rect":
            x, y, width, height = (float(element.get(key)) for key in ("x", "y", "width", "height"))
            yield False, f"box at {x:g},{y:g}", (x, y, x + width, y + height)


def wires(root):
    for wire in root.iter(SVG + "polyline"):
        points = [tuple(map(float, point.split(","))) for point in wire.get("points").split()]
        yield [(min(a[0], b[0]), min(a[1], b[1]), max(a[0], b[0]), max(a[1], b[1])) for a, b in zip(points, points[1:])]


def overlap(a, b):
    return a[0] < b[2] and b[0] < a[2] and a[1] < b[3] and b[1] < a[3]


def touch(a, b):
    return a[0] <= b[2] and b[0] <= a[2] and a[1] <= b[3] and b[1] <= a[3]


def holds(outer, inner):
    return outer[0] <= inner[0] and outer[1] <= inner[1] and inner[2] <= outer[2] and inner[3] <= outer[3]


def problems(path):
    root = ElementTree.parse(path).getroot()
    left, top, width, height = map(float, root.get("viewBox").split())
    canvas = (left, top, left + width, top + height)
    found = list(shapes(root))
    for _, name, box in found:
        if not holds(canvas, box):
            yield f"{name} is outside the picture"
    for i, (text, name, box) in enumerate(found):
        for other_text, other, against in found[i + 1 :]:
            if not overlap(box, against):
                continue
            if text and other_text:
                yield f"{name} overlaps {other}"
            elif text or other_text:
                if not (holds(against, box) if text else holds(box, against)):
                    yield f"{name} overlaps {other}"
            elif not (holds(box, against) or holds(against, box)):
                yield f"{name} overlaps {other}"
    drawn = list(wires(root))
    for i, wire in enumerate(drawn):
        for segment in wire:
            for text, name, box in found:
                if touch(segment, box) if text else overlap(segment, box):
                    yield f"a wire at {segment[0]:g},{segment[1]:g} crosses {name}"
            for other in drawn[i + 1 :]:
                for against in other:
                    if touch(segment, against):
                        yield f"wires at {segment[0]:g},{segment[1]:g} and {against[0]:g},{against[1]:g} meet"


found = list(problems(sys.argv[1]))
print("\n".join(found))
sys.exit(1 if found else 0)
