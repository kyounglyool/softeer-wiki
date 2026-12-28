USE sakila;

-- ============================================================
-- 1. 데이터 확인
-- ============================================================
-- TODO: 8개 테이블의 행 수 조회

-- ============================================================
-- 3. STEP 0 - 진단 문제
-- ============================================================

-- 0-1. 활성 고객을 성, 이름 순으로 조회
SELECT * FROM customer WHERE active = true ORDER BY last_name, first_name DESC;

-- 0-2. 대여료가 4 이상인 영화의 제목과 등급
SELECT title, rating FROM film WHERE rental_rate >= 4;

-- 0-3. 등급별 영화 수와 평균 대여료
SELECT count(*), avg(replacement_cost) FROM film GROUP BY rating;

-- 0-4. 고객 이름, 이메일, 소속 매장 번호
SELECT first_name, last_name, email, store.store_id AS store_id FROM customer JOIN store on customer.store_id = store.store_id;

-- 0-5. 평균 대여료보다 대여료가 높은 영화
SELECT f.*, j.cnt, j.avg_cost
FROM film AS f
JOIN (
    SELECT rating,
           COUNT(*) AS cnt,
           AVG(replacement_cost) AS avg_cost
    FROM film
    GROUP BY rating
) AS j
  ON f.rating = j.rating
WHERE f.replacement_cost >= j.avg_cost;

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
-- 매장 기준: 대여한 재고(inventory)가 있는 매장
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
