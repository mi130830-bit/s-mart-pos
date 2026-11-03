from PIL import Image

img = Image.open('/tmp/photo_5637538985_1356.jpg')
w, h = img.size

# Crop row 2 specifically
row2 = img.crop((int(0.05*w), int(0.28*h), int(0.95*w), int(0.35*h)))
row2.save('/tmp/row2.jpg')

# Crop row 10 specifically
row10 = img.crop((int(0.05*w), int(0.60*h), int(0.95*w), int(0.68*h)))
row10.save('/tmp/row10.jpg')

print("Cropped successfully on LXC 104!")
