USE sakila;

WITH film_summarize AS (SELECT c.name                                  AS category_name,
                               f.title,
                               SUM(p.amount)                           AS total_amount,
                               RANK() OVER (
                                   PARTITION BY c.category_id
                                   ORDER BY SUM(p.amount) DESC
                                   )                                   AS ranking
                        FROM sakila.category c
                                 JOIN sakila.film_category fc ON c.category_id = fc.category_id
                                 JOIN sakila.film f ON fc.film_id = f.film_id
                                 JOIN sakila.inventory i ON f.film_id = i.film_id
                                 JOIN sakila.rental r ON i.inventory_id = r.inventory_id
                                 JOIN sakila.payment p ON r.rental_id = p.rental_id
                        GROUP BY c.category_id, c.name, f.film_id, f.title)
SELECT category_name, title, total_amount, ranking
FROM film_summarize
WHERE ranking <= 3
ORDER BY category_name, ranking;

WITH film_summarize AS (SELECT c.name                                  AS category_name,
                               f.title,
                               SUM(p.amount)                           AS total_amount,
                               RANK() OVER (
                                   PARTITION BY c.category_id
                                   ORDER BY SUM(p.amount) DESC
                                   )                                   AS ranking
                        FROM sakila.category c
                                 JOIN sakila.film_category fc ON c.category_id = fc.category_id
                                 JOIN sakila.film f ON fc.film_id = f.film_id
                                 JOIN sakila.inventory i ON f.film_id = i.film_id
                                 JOIN sakila.rental r ON i.inventory_id = r.inventory_id
                                 JOIN sakila.payment p ON r.rental_id = p.rental_id
                        GROUP BY c.category_id, c.name, f.film_id, f.title)
SELECT category_name, ranking, COUNT(*) AS tie_cnt
FROM film_summarize
WHERE ranking <= 3
GROUP BY category_name, ranking
HAVING COUNT(*) > 1;

SELECT category_name, title, total_amount, ranking
FROM (
    SELECT c.name AS category_name,
           f.title,
           SUM(p.amount) AS total_amount,
           RANK() OVER (
               PARTITION BY c.category_id
               ORDER BY SUM(p.amount) DESC
           ) AS ranking
    FROM sakila.category AS c
    JOIN sakila.film_category AS fc ON c.category_id = fc.category_id
    JOIN sakila.film AS f      ON fc.film_id = f.film_id
    JOIN sakila.inventory AS i ON f.film_id = i.film_id
    JOIN sakila.rental AS r    ON i.inventory_id = r.inventory_id
    JOIN sakila.payment AS p   ON r.rental_id = p.rental_id
    GROUP BY c.category_id, c.name, f.film_id, f.title
) AS film_summarize
WHERE ranking <= 3
ORDER BY category_name, ranking;

WITH customer_payments AS (SELECT store.store_id, p.customer_id, DATE_FORMAT(payment_date, '%Y-%m') AS "month", amount
                           FROM store
                                    JOIN sakila.inventory i ON store.store_id = i.store_id
                                    JOIN sakila.rental r ON i.inventory_id = r.inventory_id
                                    JOIN sakila.payment p ON r.rental_id = p.rental_id),
     customer_payment_summarize_per_month AS (SELECT store_id, customer_id, month, SUM(amount) AS total_amount
                                              FROM customer_payments
                                              GROUP BY store_id, customer_id, month),
     customer_payment_ranking AS (SELECT store_id,
                                         customer_id,
                                         month,
                                         total_amount,
                                         ROW_NUMBER() OVER (
                                             PARTITION BY month, store_id
                                             ORDER BY total_amount DESC, customer_id
                                             ) AS ranking
                                  FROM customer_payment_summarize_per_month)
SELECT month AS '월', store_id AS '매장', customer_id AS '고객', total_amount AS '총액', ranking AS '순위'
FROM customer_payment_ranking
WHERE ranking <= 5
ORDER BY month, store_id, ranking;

WITH numbered AS (SELECT customer_id,
          rental_id,
          rental_date,
          ROW_NUMBER() OVER (
              PARTITION BY customer_id
              ORDER BY rental_date DESC, rental_id DESC
          ) AS rn
   FROM rental)
SELECT * FROM numbered WHERE rn = 1;

WITH customer_monthly_payments AS (SELECT customer_id, SUM(amount) AS total, DATE_FORMAT(payment_date, '%Y-%m') AS "month"
FROM payment
GROUP BY customer_id, DATE_FORMAT(payment_date, '%Y-%m'))
SELECT *, SUM(total) OVER (
           PARTITION BY customer_id
           ORDER BY month
       ) AS prefix_total FROM customer_monthly_payments;

EXPLAIN
SELECT c.customer_id,
       c.last_name,
       r.rental_date,
       f.title
FROM sakila.customer AS c
JOIN sakila.rental AS r    ON c.customer_id = r.customer_id
JOIN sakila.inventory AS i ON r.inventory_id = i.inventory_id
JOIN sakila.film AS f      ON i.film_id = f.film_id
WHERE c.customer_id = 1;
