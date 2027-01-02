# Describes a picture in letters: colors.py <file.bmp>. Works where there is nothing else to look at pictures with.
import struct, sys
data = open(sys.argv[1], "rb").read()
start, = struct.unpack_from("<I", data, 10)
width, height = struct.unpack_from("<ii", data, 18)
bits, = struct.unpack_from("<H", data, 28)
step, row = bits // 8, (width * bits // 8 + 3) // 4 * 4
NAMES = {"R": (255, 0, 0), "G": (0, 255, 0), "B": (0, 0, 255), "Y": (255, 255, 0), "#": (0, 0, 0), ".": (255, 255, 255),
         "-": (128, 128, 128), ",": (200, 200, 200), "+": (64, 64, 64), "r": (128, 0, 0), "g": (0, 128, 0), "b": (0, 0, 128), "y": (128, 128, 0)}

def pixel(x, y):
    line = y if height < 0 else height - 1 - y
    blue, green, red = data[start + line * row + x * step:][:3]
    return red, green, blue

columns, rows = 50, 54
print(f"{width} by {abs(height)}, one letter is {width / columns:.0f} by {abs(height) / rows:.0f}")
for y in range(rows):
    line = ""
    for x in range(columns):
        color = pixel(int((x + 0.5) * width / columns), int((y + 0.5) * abs(height) / rows))
        line += min(NAMES, key=lambda name: sum((a - b) ** 2 for a, b in zip(NAMES[name], color)))
    print(line)
