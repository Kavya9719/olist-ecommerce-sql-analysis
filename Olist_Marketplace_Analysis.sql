/*
PROJECT: Olist E-commerce Marketplace Business Intelligence & Operational Performance Analysis
DATABASE: SQLite
DATASET: Olist Brazilian E-Commerce Public Dataset

This file consolidates the SQL analyses completed in the project.
Run it against the existing Olist SQLite database.

Tables used:
orders, order_items, customers, payments, reviews, products,
sellers, category_translation

Note:
- The original overall-performance query uses the alias Total_Customers
  for COUNT(DISTINCT o.customer_id). In this dataset customer_id is an
  order-level customer record, not the persistent unique-buyer identifier.
  Query 2 separately counts customer_unique_id for unique buyers.
- Revenue in the monthly and category/seller analyses is product price
  (oi.price), excluding freight. Freight is shown separately where relevant.
- RFM monetary value uses payment_value, as in the executed analysis.
*/

.headers on
.mode column

/* =========================================================
   1. OVERALL MARKETPLACE PERFORMANCE
   ========================================================= */

SELECT
    COUNT(DISTINCT oi.order_id) AS Total_Orders,
    COUNT(DISTINCT o.customer_id) AS Total_Customers,
    ROUND(SUM(oi.price), 2) AS Total_Product_Revenue,
    ROUND(SUM(oi.freight_value), 2) AS Total_Freight,
    ROUND(AVG(oi.price), 2) AS Average_Item_Value
FROM order_items oi
JOIN orders o ON oi.order_id = o.order_id;


/* =========================================================
   2. UNIQUE BUYERS
   ========================================================= */

SELECT
    COUNT(DISTINCT c.customer_unique_id) AS Unique_Customers
FROM orders o
JOIN customers c
    ON o.customer_id = c.customer_id
JOIN order_items oi
    ON o.order_id = oi.order_id;


/* =========================================================
   3. ORDER STATUS DISTRIBUTION
   ========================================================= */

SELECT
    order_status,
    COUNT(*) AS Total_Orders,
    ROUND(
        COUNT(*) * 100.0 /
        (SELECT COUNT(*) FROM orders), 2
    ) AS Percentage
FROM orders
GROUP BY order_status
ORDER BY Total_Orders DESC;


/* =========================================================
   4. MONTHLY REVENUE TREND
   Delivered orders; revenue is product price, excluding freight.
   ========================================================= */

SELECT
    strftime('%Y-%m', o.order_purchase_timestamp) AS Month,
    COUNT(DISTINCT o.order_id) AS Total_Orders,
    ROUND(SUM(oi.price), 2) AS Revenue
FROM orders o
JOIN order_items oi
    ON o.order_id = oi.order_id
WHERE o.order_status = 'delivered'
GROUP BY Month
ORDER BY Month;


/* =========================================================
   5. DELIVERY PERFORMANCE
   Negative average days vs estimate means delivery was earlier
   than the estimated date.
   ========================================================= */

SELECT
    COUNT(*) AS Delivered_Orders,
    SUM(
        CASE
            WHEN julianday(order_delivered_customer_date) >
                 julianday(order_estimated_delivery_date)
            THEN 1
            ELSE 0
        END
    ) AS Late_Deliveries,
    ROUND(
        AVG(
            julianday(order_delivered_customer_date) -
            julianday(order_estimated_delivery_date)
        ), 2
    ) AS Average_Days_Vs_Estimate
FROM orders
WHERE order_status = 'delivered'
AND order_delivered_customer_date IS NOT NULL
AND order_estimated_delivery_date IS NOT NULL;


/* =========================================================
   6. CUSTOMER SATISFACTION VS DELIVERY
   Review averages are calculated per order before grouping.
   This is an association, not proof of causation.
   ========================================================= */

WITH Delivery_Status AS (
    SELECT
        order_id,
        CASE
            WHEN julianday(order_delivered_customer_date) >
                 julianday(order_estimated_delivery_date)
            THEN 'Late'
            ELSE 'On Time'
        END AS Delivery_Result
    FROM orders
    WHERE order_status = 'delivered'
      AND order_delivered_customer_date IS NOT NULL
      AND order_estimated_delivery_date IS NOT NULL
),
Review_Data AS (
    SELECT
        order_id,
        AVG(review_score) AS Average_Review
    FROM reviews
    GROUP BY order_id
)
SELECT
    ds.Delivery_Result,
    COUNT(*) AS Total_Orders,
    ROUND(AVG(rd.Average_Review), 2) AS Average_Review_Score
FROM Delivery_Status ds
JOIN Review_Data rd
    ON ds.order_id = rd.order_id
GROUP BY ds.Delivery_Result;


/* =========================================================
   7. TOP 10 SELLERS BY PRODUCT REVENUE
   ========================================================= */

SELECT
    s.seller_id,
    s.seller_city,
    COUNT(DISTINCT oi.order_id) AS Total_Orders,
    ROUND(SUM(oi.price), 2) AS Total_Revenue,
    ROUND(SUM(oi.freight_value), 2) AS Total_Freight
FROM sellers s
JOIN order_items oi
    ON s.seller_id = oi.seller_id
GROUP BY s.seller_id, s.seller_city
ORDER BY Total_Revenue DESC
LIMIT 10;


/* =========================================================
   8. TOP 10 PRODUCT CATEGORIES BY PRODUCT REVENUE
   ========================================================= */

SELECT
    COALESCE(
        ct.product_category_name_english,
        p.product_category_name
    ) AS Category,
    COUNT(DISTINCT oi.order_id) AS Total_Orders,
    COUNT(*) AS Items_Sold,
    ROUND(SUM(oi.price), 2) AS Total_Revenue
FROM order_items oi
JOIN products p
    ON oi.product_id = p.product_id
LEFT JOIN category_translation ct
    ON p.product_category_name = ct.product_category_name
GROUP BY Category
ORDER BY Total_Revenue DESC
LIMIT 10;


/* =========================================================
   9. PAYMENT METHOD ANALYSIS
   Orders are counted distinctly; payment values are summed
   across payment records.
   ========================================================= */

SELECT
    payment_type,
    COUNT(DISTINCT order_id) AS Total_Orders,
    ROUND(SUM(payment_value), 2) AS Total_Payment_Value,
    ROUND(AVG(payment_value), 2) AS Average_Payment
FROM payments
GROUP BY payment_type
ORDER BY Total_Payment_Value DESC;


/* =========================================================
   10. SELLER DELIVERY PERFORMANCE
   Each seller/order pair is counted once, even if the seller
   supplied multiple items in that order. Late delivery is an
   order-level outcome and does not establish sole seller fault.
   ========================================================= */

WITH Seller_Orders AS (
    SELECT DISTINCT
        oi.seller_id,
        o.order_id,
        o.order_purchase_timestamp,
        o.order_delivered_customer_date,
        o.order_estimated_delivery_date
    FROM order_items oi
    JOIN orders o ON oi.order_id = o.order_id
    WHERE o.order_status = 'delivered'
      AND o.order_delivered_customer_date IS NOT NULL
      AND o.order_estimated_delivery_date IS NOT NULL
)
SELECT
    so.seller_id,
    s.seller_city,
    COUNT(*) AS Total_Orders,
    ROUND(AVG(
        julianday(so.order_delivered_customer_date) -
        julianday(so.order_purchase_timestamp)
    ), 2) AS Average_Delivery_Days,
    SUM(
        CASE
            WHEN julianday(so.order_delivered_customer_date) >
                 julianday(so.order_estimated_delivery_date)
            THEN 1 ELSE 0
        END
    ) AS Late_Deliveries
FROM Seller_Orders so
JOIN sellers s ON so.seller_id = s.seller_id
GROUP BY so.seller_id, s.seller_city
HAVING COUNT(*) >= 50
ORDER BY Late_Deliveries DESC
LIMIT 15;


/* =========================================================
   11. RFM CUSTOMER SEGMENTATION
   Recency is measured relative to the latest purchase date
   in the included delivered-order population. Monetary value
   is based on payment_value.
   ========================================================= */

WITH Customer_Orders AS (
    SELECT
        c.customer_unique_id,
        o.order_id,
        o.order_purchase_timestamp,
        SUM(p.payment_value) AS Order_Value
    FROM customers c
    JOIN orders o ON c.customer_id = o.customer_id
    JOIN payments p ON o.order_id = p.order_id
    WHERE o.order_status = 'delivered'
    GROUP BY c.customer_unique_id, o.order_id, o.order_purchase_timestamp
),
Customer_RFM AS (
    SELECT
        customer_unique_id,
        CAST(
            julianday((SELECT MAX(order_purchase_timestamp) FROM Customer_Orders)) -
            julianday(MAX(order_purchase_timestamp))
            AS INTEGER
        ) AS Recency_Days,
        COUNT(*) AS Frequency,
        ROUND(SUM(Order_Value), 2) AS Monetary
    FROM Customer_Orders
    GROUP BY customer_unique_id
),
RFM_Scores AS (
    SELECT *,
        NTILE(5) OVER (ORDER BY Recency_Days DESC) AS R_Score,
        NTILE(5) OVER (ORDER BY Frequency ASC) AS F_Score,
        NTILE(5) OVER (ORDER BY Monetary ASC) AS M_Score
    FROM Customer_RFM
),
Segments AS (
    SELECT *,
        CASE
            WHEN R_Score >= 4 AND F_Score >= 4 AND M_Score >= 4 THEN 'Champions'
            WHEN R_Score >= 3 AND F_Score >= 3 THEN 'Loyal Customers'
            WHEN R_Score <= 2 AND F_Score >= 3 THEN 'At Risk'
            WHEN R_Score <= 2 AND F_Score <= 2 THEN 'Lost / Inactive'
            ELSE 'Potential Customers'
        END AS Customer_Segment
    FROM RFM_Scores
)
SELECT
    Customer_Segment,
    COUNT(*) AS Customer_Count,
    ROUND(AVG(Monetary), 2) AS Average_Spending
FROM Segments
GROUP BY Customer_Segment
ORDER BY Customer_Count DESC;
