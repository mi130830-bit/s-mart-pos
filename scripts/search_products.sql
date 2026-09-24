SELECT id, name, costPrice, retailPrice, stockQuantity FROM product 
WHERE isActive = 1 AND (
    name LIKE '%แค้ม%' 
    OR name LIKE '%แคมป์%' 
    OR name LIKE '%กิ๊บ%' 
    OR name LIKE '%กิ๊ป%' 
    OR name LIKE '%รัดท่อ%'
)
LIMIT 30;

SELECT id, name, costPrice, retailPrice, stockQuantity FROM product 
WHERE isActive = 1 AND (
    name LIKE '%บอลวาล์ว%2%' 
    OR name LIKE '%LUCKY%'
)
LIMIT 30;

SELECT id, name, costPrice, retailPrice, stockQuantity FROM product 
WHERE isActive = 1 AND (
    name LIKE '%ข้องอ%1/2%' 
    OR name LIKE '%ข้อต่อตรง%1"%' 
    OR name LIKE '%ข้องอ%1"%' 
    OR name LIKE '%ข้องอ%1.1/2%'
    OR name LIKE '%ฝาครอบ%3"%'
)
LIMIT 30;
