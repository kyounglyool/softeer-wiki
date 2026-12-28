USE sakila;

-- ============================================================
-- 1. 데이터 확인
-- ============================================================

-- 8개 테이블의 행 수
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

-- NULL을 허용하는 연결 컬럼과 날짜 컬럼의 실제 NULL 개수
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

-- 1-2 확인. 위 결과가 0건인 이유: 전체 고객 수와 대여 이력이 있는 고객 수를 비교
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
-- 매장 기준: 대여한 재고(inventory)가 있는 매장
-- 활성 고객 수: 그 매장의 재고를 한 번이라도 빌린 활성 고객 수 (매장에 소속된 고객 수가 아님)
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
