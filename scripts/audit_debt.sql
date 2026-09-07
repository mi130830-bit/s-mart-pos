-- 1. All customers with negative currentDebt
SELECT 
    c.id, 
    CONCAT(c.firstName, ' ', COALESCE(c.lastName, '')) as customer_name,
    c.phone,
    c.currentDebt,
    COALESCE(t.tx_sum, 0) as tx_sum,
    COALESCE(o.unpaid_sum, 0) as unpaid_orders_sum,
    COALESCE(o.unpaid_count, 0) as unpaid_count
FROM customer c
LEFT JOIN (
    SELECT customerId, SUM(amount) as tx_sum 
    FROM debtor_transaction 
    GROUP BY customerId
) t ON c.id = t.customerId
LEFT JOIN (
    SELECT 
        customerId, 
        SUM(grandTotal - COALESCE(received, 0)) as unpaid_sum,
        COUNT(*) as unpaid_count
    FROM `order`
    WHERE paymentMethod = 'credit' AND status = 'COMPLETED' AND (received IS NULL OR received < grandTotal)
    GROUP BY customerId
) o ON c.id = o.customerId
WHERE c.currentDebt < 0
ORDER BY c.currentDebt ASC;

-- 2. Discrepancy between customer.currentDebt and debtor_transaction sum
SELECT 
    c.id, 
    CONCAT(c.firstName, ' ', COALESCE(c.lastName, '')) as customer_name,
    c.currentDebt,
    COALESCE(t.tx_sum, 0) as tx_sum,
    ROUND(c.currentDebt - COALESCE(t.tx_sum, 0), 2) as diff
FROM customer c
JOIN (
    SELECT customerId, SUM(amount) as tx_sum 
    FROM debtor_transaction 
    GROUP BY customerId
) t ON c.id = t.customerId
WHERE ABS(c.currentDebt - t.tx_sum) > 0.01
ORDER BY ABS(c.currentDebt - t.tx_sum) DESC
LIMIT 20;

-- 3. Discrepancy between customer.currentDebt and actual unpaid orders in `order` table
SELECT 
    c.id, 
    CONCAT(c.firstName, ' ', COALESCE(c.lastName, '')) as customer_name,
    c.currentDebt,
    COALESCE(o.unpaid_sum, 0) as unpaid_orders_sum,
    ROUND(c.currentDebt - COALESCE(o.unpaid_sum, 0), 2) as diff
FROM customer c
LEFT JOIN (
    SELECT 
        customerId, 
        SUM(grandTotal - COALESCE(received, 0)) as unpaid_sum
    FROM `order`
    WHERE paymentMethod = 'credit' AND status = 'COMPLETED' AND (received IS NULL OR received < grandTotal)
    GROUP BY customerId
) o ON c.id = o.customerId
WHERE (c.currentDebt != 0 OR COALESCE(o.unpaid_sum, 0) != 0)
  AND ABS(c.currentDebt - COALESCE(o.unpaid_sum, 0)) > 1.00
ORDER BY ABS(c.currentDebt - COALESCE(o.unpaid_sum, 0)) DESC
LIMIT 30;
