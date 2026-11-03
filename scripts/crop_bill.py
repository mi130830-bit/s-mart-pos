from PIL import Image

img = Image.open('C:/Users/msiri/.gemini/antigravity/brain/0ee8d250-bd8e-404f-a6f7-f8860ff72f6b/.user_uploaded/media_1791880865240_c91f3c58.jpg')
w, h = img.size

# Crop row 1 to row 10 table
# Table is roughly from y = 0.25*h to 0.70*h, x = 0.05*w to 0.95*w
table = img.crop((int(0.05*w), int(0.24*h), int(0.95*w), int(0.68*h)))
table.save('c:/pos_desktop/scripts/crop_table.jpg')

# Crop row 2 specifically
row2 = img.crop((int(0.05*w), int(0.28*h), int(0.95*w), int(0.35*h)))
row2.save('c:/pos_desktop/scripts/crop_row2.jpg')

# Crop row 3, 4
row34 = img.crop((int(0.05*w), int(0.34*h), int(0.95*w), int(0.44*h)))
row34.save('c:/pos_desktop/scripts/crop_row34.jpg')

# Crop row 10 specifically
row10 = img.crop((int(0.05*w), int(0.60*h), int(0.95*w), int(0.68*h)))
row10.save('c:/pos_desktop/scripts/crop_row10.jpg')

print("Cropped successfully!")
