"""Writes documents with a known author into a folder, for the cleaners: make-documents.py <folder> [stored]

`stored` leaves them uncompressed, because Foundation on Linux can't unpack."""
import io, os, shutil, sys, zipfile

folder, stored = sys.argv[1], "stored" in sys.argv[2:]
os.makedirs(folder, exist_ok=True)
NAME, WHEN = "Nadia Example", "2026-12-14T18:42:00Z"
HEAD = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
CORE = f'{HEAD}<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"><dc:title>Plan &amp; budget</dc:title><dc:creator>{NAME}</dc:creator><cp:lastModifiedBy>{NAME}</cp:lastModifiedBy><dcterms:created xsi:type="dcterms:W3CDTF">{WHEN}</dcterms:created><dcterms:modified xsi:type="dcterms:W3CDTF">{WHEN}</dcterms:modified></cp:coreProperties>'
APP = f'{HEAD}<Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/extended-properties"><Application>Microsoft Office</Application><Company>{NAME} Ltd</Company></Properties>'
RELS = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
W = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
S = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
JPEG = bytes.fromhex("ffd8ffe000104a46494600010100000100010000ffdb004300080606070605080707070909080a0c140d0c0b0b0c1912130f141d1a1f1e1d1a1c1c20242e2720222c231c1c2837292c30313434341f27393d38323c2e333432ffc0000b080001000101011100ffc4001f0000010501010101010100000000000000000102030405060708090a0bffc400b5100002010303020403050504040000017d01020300041105122131410613516107227114328191a1082342b1c11552d1f02433627282090a161718191a25262728292a3435363738393a434445464748494a535455565758595a636465666768696a737475767778797a838485868788898a92939495969798999aa2a3a4a5a6a7a8a9aab2b3b4b5b6b7b8b9bac2c3c4c5c6c7c8c9cad2d3d4d5d6d7d8d9dae1e2e3e4e5e6e7e8e9eaf1f2f3f4f5f6f7f8f9faffda0008010100003f00fbd3ffd9")


def package(name, parts, kind, main):
    types = f'{HEAD}<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Default Extension="jpeg" ContentType="image/jpeg"/><Override PartName="/{main}" ContentType="{kind}"/>'
    types += '<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/><Override PartName="/docProps/app.xml" ContentType="application/vnd.openxmlformats-officedocument.extended-properties+xml"/>'
    types += "".join(f'<Override PartName="/{p}" ContentType="{t}"/>' for p, (t, _) in parts.items() if t) + "</Types>"
    rels = f'{HEAD}<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="{RELS}/officeDocument" Target="{main}"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/><Relationship Id="rId3" Type="{RELS}/extended-properties" Target="docProps/app.xml"/></Relationships>'
    with zipfile.ZipFile(os.path.join(folder, name), "w", zipfile.ZIP_STORED if stored else zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", types); z.writestr("_rels/.rels", rels)
        for path, (_, text) in parts.items(): z.writestr(path, text)
        z.writestr("docProps/core.xml", CORE); z.writestr("docProps/app.xml", APP)


WORD = "application/vnd.openxmlformats-officedocument.wordprocessingml"
package("letter.docx", {
    "word/document.xml": (None, f'{HEAD}<w:document xmlns:w="{W}"><w:body><w:p><w:r><w:t>Dear all,</w:t></w:r><w:ins w:id="1" w:author="{NAME}" w:date="{WHEN}"><w:r><w:t xml:space="preserve"> added later</w:t></w:r></w:ins></w:p></w:body></w:document>'),
    "word/comments.xml": (WORD + ".comments+xml", f'{HEAD}<w:comments xmlns:w="{W}"><w:comment w:id="0" w:author="{NAME}" w:initials="NE" w:date="{WHEN}"><w:p><w:r><w:t>Is this right?</w:t></w:r></w:p></w:comment></w:comments>'),
    "word/_rels/document.xml.rels": (None, f'{HEAD}<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="{RELS}/comments" Target="comments.xml"/><Relationship Id="rId2" Type="{RELS}/image" Target="media/image1.jpeg"/></Relationships>'),
    "word/media/image1.jpeg": (None, JPEG)}, WORD + ".document.main+xml", "word/document.xml")
SHEET = "application/vnd.openxmlformats-officedocument.spreadsheetml"
package("table.xlsx", {
    "xl/workbook.xml": (None, f'{HEAD}<workbook xmlns="{S}" xmlns:r="{RELS}"><sheets><sheet name="Sheet1" sheetId="1" r:id="rId1"/></sheets></workbook>'),
    "xl/_rels/workbook.xml.rels": (None, f'{HEAD}<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="{RELS}/worksheet" Target="worksheets/sheet1.xml"/></Relationships>'),
    "xl/worksheets/sheet1.xml": (SHEET + ".worksheet+xml", f'{HEAD}<worksheet xmlns="{S}"><sheetData><row r="1"><c r="A1"><v>42</v></c></row></sheetData></worksheet>')}, SHEET + ".sheet.main+xml", "xl/workbook.xml")
try:
    from pptx import Presentation
    deck = Presentation(); deck.slides.add_slide(deck.slide_layouts[0]).shapes.title.text = "Hello"
    deck.core_properties.author = NAME; deck.core_properties.created = __import__("datetime").datetime(2026, 12, 14)
    memory = io.BytesIO(); deck.save(memory)
    with zipfile.ZipFile(memory) as old, zipfile.ZipFile(os.path.join(folder, "slides.pptx"), "w", zipfile.ZIP_STORED if stored else zipfile.ZIP_DEFLATED) as new:
        for item in old.infolist(): new.writestr(item.filename, old.read(item.filename))
except ImportError:
    P = "http://schemas.openxmlformats.org/presentationml/2006/main"
    package("slides.pptx", {"ppt/presentation.xml": (None, f'{HEAD}<p:presentation xmlns:p="{P}"/>')}, "application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml", "ppt/presentation.xml")

music = bytes([0xFF, 0xFB, 0x90, 0x64]) + bytes(range(256)) * 4
text = b"\0" + NAME.encode()
frame = b"TPE1" + len(text).to_bytes(4, "big") + b"\0\0" + text
size = len(frame) + 64
id3 = b"ID3\x03\0\0" + bytes([size >> 21 & 127, size >> 14 & 127, size >> 7 & 127, size & 127]) + frame + bytes(64)
item = b"Artist\0" + NAME.encode(); ape_item = len(item[7:]).to_bytes(4, "little") + bytes(4) + item
def ape(flags): return b"APETAGEX" + (2000).to_bytes(4, "little") + (len(ape_item) + 32).to_bytes(4, "little") + (1).to_bytes(4, "little") + flags.to_bytes(4, "little") + bytes(8)
id3v1 = b"TAG" + b"Song".ljust(30, b"\0") + NAME.encode().ljust(30, b"\0") + bytes(65)
open(os.path.join(folder, "music-only.mp3"), "wb").write(music)
open(os.path.join(folder, "song.mp3"), "wb").write(id3 + id3 + music + ape(0xA0000000) + ape_item + ape(0x80000000) + id3v1)

# One that Word and Acrobat could have written, made with pikepdf: packed the way they do it, and unpacked the way iOS does it.
samples = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Documents")
for name in os.listdir(samples): shutil.copy(os.path.join(samples, name), folder)
