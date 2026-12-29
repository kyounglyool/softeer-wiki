USE sakila;

-- ============================================================
-- 1. 데이터 확인
-- ============================================================

SELECT 'customer' AS table_name, COUNT(*) AS row_count FROM customer
UNION ALL SELECT 'rental', COUNT(*) FROM rental
UNION ALL SELECT 'payment', COUNT(*) FROM payment
UNION ALL SELECT 'inventory', COUNT(*) FROM inventory
UNION ALL SELECT 'film', COUNT(*) FROM film
UNION ALL SELECT 'film_category', COUNT(*) FROM film_category
UNION ALL SELECT 'category', COUNT(*) FROM category
UNION ALL SELECT 'store', COUNT(*) FROM store;

-- ============================================================
-- 2. 데이터 관계와 그레인 파악
-- ============================================================

SELECT 'rental.return_date' AS column_name, COUNT(*) AS total_rows, SUM(return_date IS NULL) AS null_count FROM rental
UNION ALL SELECT 'film.original_language_id', COUNT(*), SUM(original_language_id IS NULL) FROM film
UNION ALL SELECT 'film.release_year', COUNT(*), SUM(release_year IS NULL) FROM film
UNION ALL SELECT 'payment.rental_id', COUNT(*), SUM(rental_id IS NULL) FROM payment
UNION ALL SELECT 'payment.last_update', COUNT(*), SUM(last_update IS NULL) FROM payment
UNION ALL SELECT 'customer.last_update', COUNT(*), SUM(last_update IS NULL) FROM customer;

-- ============================================================
-- 3. STEP 0 - 진단 문제
-- ============================================================

-- 0-1. 활성 고객을 성, 이름 순으로 조회
SELECT * FROM customer WHERE active = true ORDER BY last_name, first_name;

-- 0-2. 대여료가 4 이상인 영화의 제목과 등급
SELECT title, rating FROM film WHERE rental_rate >= 4;

-- 0-3. 등급별 영화 수와 평균 대여료
SELECT rating, COUNT(*) AS film_count, AVG(rental_rate) AS avg_rental_rate FROM film GROUP BY rating;

-- 0-4. 고객 이름, 이메일, 소속 매장 번호
SELECT first_name, last_name, email, store.store_id AS store_id FROM customer JOIN store on customer.store_id = store.store_id;

-- 0-5. 평균 대여료보다 대여료가 높은 영화
SELECT film_id, title, rental_rate
FROM film
WHERE rental_rate > (SELECT AVG(rental_rate) FROM film);

-- ============================================================
-- 4. STEP 1 - 다중 JOIN과 집계
-- ============================================================

-- 1-1. 비즈니스 질문: 어떤 영화 카테고리가 많이 대여되고 매출이 높은가?
-- 사용한 테이블: film_category, inventory, rental, payment, category
SELECT category.name, j.revenue, j.cnt
FROM (SELECT film_category.category_id,
             SUM(payment.amount) AS revenue,
             COUNT(*) AS cnt
      FROM film_category
               JOIN inventory ON inventory.film_id = film_category.film_id
               JOIN rental ON rental.inventory_id = inventory.inventory_id
               JOIN payment ON payment.rental_id = rental.rental_id
      GROUP BY film_category.category_id) AS j
         JOIN category ON j.category_id = category.category_id
ORDER BY j.revenue DESC;

-- 1-2. 비즈니스 질문: 한 번도 대여하지 않은 고객은 누구인가?
-- 사용한 테이블: customer, rental
SELECT c.customer_id, c.first_name, c.last_name, c.email
FROM customer AS c
LEFT JOIN rental AS r
  ON c.customer_id = r.customer_id
WHERE r.rental_id IS NULL;

SELECT (SELECT COUNT(*) FROM customer) AS total_customers,
       (SELECT COUNT(DISTINCT customer_id) FROM rental) AS customers_with_rental;

-- 1-3. 비즈니스 질문: 30회 이상 대여한 고객은 누구이고, 얼마를 결제했는가?
-- 사용한 테이블: rental, payment, customer
select rental.customer_id, count(*) as cnt, sum(p.amount)
from rental
         join sakila.payment p on rental.rental_id = p.rental_id
         join sakila.customer c on c.customer_id = rental.customer_id
GROUP BY rental.customer_id
HAVING count(*) >= 30;

-- 1-4. 비즈니스 질문: 매장별 활성 고객 수, 대여 건수, 매출은 얼마인가?
-- 사용한 테이블: store, inventory, rental, customer, payment
SELECT
    s.store_id,
    COUNT(DISTINCT CASE WHEN c.active = 1 THEN c.customer_id END) AS active_customers,
    COUNT(CASE WHEN c.active = 1 THEN c.customer_id END) AS active_customers_no_distinct,
    COUNT(DISTINCT r.rental_id) AS total_rentals,
    SUM(p.amount) AS total_sales
FROM store AS s
LEFT JOIN inventory AS i ON s.store_id = i.store_id
LEFT JOIN rental AS r    ON i.inventory_id = r.inventory_id
LEFT JOIN customer AS c  ON r.customer_id = c.customer_id
LEFT JOIN payment AS p   ON r.rental_id = p.rental_id
GROUP BY s.store_id;

-- ============================================================
-- 5. STEP 2 - 서브쿼리, CTE, 조건부 로직
-- ============================================================

-- 2-1. 비즈니스 질문: 고객이 자신의 평균 결제액보다 크게 결제한 내역은 무엇인가?
-- 사용한 테이블: payment
WITH customer_avg AS (SELECT AVG(amount) AS avg_amount, customer_id
                      FROM payment
                      GROUP BY payment.customer_id)
SELECT payment.customer_id, payment.payment_id, payment_date, amount, avg_amount
FROM payment
         JOIN customer_avg ON payment.customer_id = customer_avg.customer_id
WHERE customer_avg.avg_amount < amount;

-- 2-2. 비즈니스 질문: 총 결제액 등급별 고객 수와 매출은 얼마인가?
-- 사용한 테이블: payment
WITH customer_summarize AS (SELECT SUM(amount) AS total,
                                   customer_id,
                                   CASE
                                       WHEN SUM(amount) >= 150 THEN 'VIP'
                                       WHEN SUM(amount) >= 75 THEN 'NORMAL'
                                       ELSE 'LIGHT'
                                       END     AS customer_type
                            FROM payment
                            GROUP BY payment.customer_id)
SELECT customer_type, COUNT(*) AS total_cnt, SUM(total) AS total_amount
FROM customer_summarize
GROUP BY customer_type;

-- 2-3. 비즈니스 질문: 매장별 월 매출은 전월보다 얼마나 늘거나 줄었는가?
-- 사용한 테이블: store, inventory, rental, payment
WITH store_payments AS (SELECT store.store_id AS store_id, DATE_FORMAT(payment_date, '%Y-%m') AS ym, amount
                        FROM store
                                 JOIN sakila.inventory i ON store.store_id = i.store_id
                                 JOIN sakila.rental r ON i.inventory_id = r.inventory_id
                                 JOIN sakila.payment p ON r.rental_id = p.rental_id)
SELECT store_id,
       ym,
       SUM(amount) AS total_amount,
       LAG(SUM(amount)) OVER (
           PARTITION BY store_id
           ORDER BY ym
           )
                   AS prev_total_amount,
       SUM(amount) - LAG(SUM(amount)) OVER (
           PARTITION BY store_id
           ORDER BY ym
           )
                   AS diff_amount,
       LAG(ym) OVER (
           PARTITION BY store_id
           ORDER BY ym
           )
                   AS prev_ym
FROM store_payments
GROUP BY store_id, ym;

-- ============================================================
-- 6. STEP 3 - 검증 쿼리
-- ============================================================

-- 3-1. 카테고리별 매출의 합과 전체 매출 비교 (1-1 검증)
WITH category_summarize AS (SELECT film_category.category_id,
                                   SUM(payment.amount) AS revenue,
                                   COUNT(*) AS cnt
                            FROM film_category
                                     JOIN inventory ON inventory.film_id = film_category.film_id
                                     JOIN rental ON rental.inventory_id = inventory.inventory_id
                                     JOIN payment ON payment.rental_id = rental.rental_id
                            GROUP BY film_category.category_id)
SELECT SUM(revenue) AS category_total,
       (SELECT SUM(amount) FROM payment) AS payment_total,
       SUM(revenue) - (SELECT SUM(amount) FROM payment) AS diff_amount,
       SUM(cnt) AS category_cnt,
       (SELECT COUNT(*) FROM payment) AS payment_cnt
FROM category_summarize;

SELECT film.film_id, COUNT(film_category.category_id) AS category_cnt
FROM film
         LEFT JOIN film_category ON film.film_id = film_category.film_id
GROUP BY film.film_id
HAVING COUNT(film_category.category_id) != 1;

-- 3-2. 등급별 매출과 고객 수의 합과 전체 비교 (2-2 검증)
WITH customer_summarize AS (SELECT SUM(amount) AS total,
                                   customer_id,
                                   CASE
                                       WHEN SUM(amount) >= 150 THEN 'VIP'
                                       WHEN SUM(amount) >= 75 THEN 'NORMAL'
                                       ELSE 'LIGHT'
                                       END AS customer_type
                            FROM payment
                            GROUP BY payment.customer_id),
     type_summarize AS (SELECT customer_type, COUNT(*) AS total_cnt, SUM(total) AS total_amount
                        FROM customer_summarize
                        GROUP BY customer_type)
SELECT SUM(total_amount) AS type_total,
       (SELECT SUM(amount) FROM payment) AS payment_total,
       SUM(total_amount) - (SELECT SUM(amount) FROM payment) AS diff_amount,
       SUM(total_cnt) AS type_customer_cnt,
       (SELECT COUNT(*) FROM customer) AS customer_cnt
FROM type_summarize;

SELECT c.customer_id, c.first_name, c.last_name, c.email
FROM customer AS c
LEFT JOIN payment AS p
  ON c.customer_id = p.customer_id
WHERE p.payment_id IS NULL;
