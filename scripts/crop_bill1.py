from PIL import Image

img = Image.open('/tmp/sahapleum_bill1.jpg')
w, h = img.size
# Crop table header and rows
crop_table = img.crop((0, int(h * 0.32), w, int(h * 0.55)))
crop_table.save('/tmp/bill1_table_crop.jpg')
print(f"Saved crop: {crop_table.size}")

