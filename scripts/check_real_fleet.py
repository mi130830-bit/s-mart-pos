import pymysql

conn = pymysql.connect(
    host='192.168.1.201',
    user='admin',
    password='1234',
    database='sorborikan',
    charset='utf8mb4',
    cursorclass=pymysql.cursors.DictCursor
)

with conn.cursor() as cur:
    print('--- 1. vehicle_settings ---')
    cur.execute('SELECT * FROM vehicle_settings')
    for v in cur.fetchall():
        print(v)

    print('\n--- 2. Top vehicles in delivery_history ---')
    cur.execute('SELECT vehiclePlate, COUNT(*) as count, SUM(totalAmount) as total FROM delivery_history GROUP BY vehiclePlate ORDER BY count DESC')
    for v in cur.fetchall():
        print(v)

    print('\n--- 3. Top drivers in delivery_history ---')
    cur.execute('SELECT driverName, COUNT(*) as count, SUM(totalAmount) as total FROM delivery_history GROUP BY driverName ORDER BY count DESC')
    for d in cur.fetchall():
        print(d)

    print('\n--- 4. Employees in employee_profile ---')
    cur.execute('SELECT id, employee_code, display_name, position, role_type FROM employee_profile WHERE is_active = 1')
    for e in cur.fetchall():
        print(e)

conn.close()

