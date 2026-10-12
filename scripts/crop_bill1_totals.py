from PIL import Image

img = Image.open('/tmp/sahapleum_bill1.jpg')
w, h = img.size
# Crop bottom totals
crop_totals = img.crop((int(w * 0.7), int(h * 0.65), w, int(h * 0.85)))
crop_totals.save('/tmp/bill1_totals_crop.jpg')
print(f"Saved totals crop: {crop_totals.size}")

