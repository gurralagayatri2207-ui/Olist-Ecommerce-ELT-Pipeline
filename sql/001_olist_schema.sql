BEGIN;

CREATE SCHEMA IF NOT EXISTS olist;

CREATE TABLE olist.customers (
    customer_id text NOT NULL,
    customer_unique_id text NOT NULL,
    customer_zip_code_prefix varchar(5) NOT NULL,
    customer_city text NOT NULL,
    customer_state text NOT NULL,
    PRIMARY KEY (customer_id)
);

CREATE TABLE olist.category_translation (
    product_category_name text NOT NULL,
    product_category_name_english text NOT NULL,
    PRIMARY KEY (product_category_name)
);

CREATE TABLE olist.products (
    product_id text NOT NULL,
    product_category_name text,
    product_name_lenght integer CHECK (product_name_lenght >= 0),
    product_description_lenght integer CHECK (product_description_lenght >= 0),
    product_photos_qty integer CHECK (product_photos_qty >= 0),
    product_weight_g integer CHECK (product_weight_g >= 0),
    product_length_cm integer CHECK (product_length_cm >= 0),
    product_height_cm integer CHECK (product_height_cm >= 0),
    product_width_cm integer CHECK (product_width_cm >= 0),
    PRIMARY KEY (product_id)
);

CREATE TABLE olist.sellers (
    seller_id text NOT NULL,
    seller_zip_code_prefix varchar(5) NOT NULL,
    seller_city text NOT NULL,
    seller_state text NOT NULL,
    PRIMARY KEY (seller_id)
);

CREATE TABLE olist.orders (
    order_id text NOT NULL,
    customer_id text NOT NULL REFERENCES olist.customers(customer_id),
    order_status text NOT NULL,
    order_purchase_timestamp timestamp without time zone NOT NULL,
    order_approved_at timestamp without time zone,
    order_delivered_carrier_date timestamp without time zone,
    order_delivered_customer_date timestamp without time zone,
    order_estimated_delivery_date timestamp without time zone NOT NULL,
    PRIMARY KEY (order_id)
);

CREATE TABLE olist.order_items (
    order_id text NOT NULL REFERENCES olist.orders(order_id),
    order_item_id integer NOT NULL CHECK (order_item_id >= 1),
    product_id text NOT NULL REFERENCES olist.products(product_id),
    seller_id text NOT NULL REFERENCES olist.sellers(seller_id),
    shipping_limit_date timestamp without time zone NOT NULL,
    price numeric(12,2) NOT NULL CHECK (price >= 0),
    freight_value numeric(12,2) NOT NULL CHECK (freight_value >= 0),
    PRIMARY KEY (order_id, order_item_id)
);

CREATE TABLE olist.order_payments (
    order_id text NOT NULL REFERENCES olist.orders(order_id),
    payment_sequential integer NOT NULL CHECK (payment_sequential >= 1),
    payment_type text NOT NULL,
    payment_installments integer NOT NULL CHECK (payment_installments >= 0),
    payment_value numeric(12,2) NOT NULL CHECK (payment_value >= 0),
    PRIMARY KEY (order_id, payment_sequential)
);

-- Review identifiers can recur across source rows.
CREATE TABLE olist.order_reviews (
    row_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    review_id text NOT NULL,
    order_id text NOT NULL REFERENCES olist.orders(order_id),
    review_score smallint NOT NULL CHECK (review_score BETWEEN 1 AND 5),
    review_comment_title text,
    review_comment_message text,
    review_creation_date timestamp without time zone NOT NULL,
    review_answer_timestamp timestamp without time zone NOT NULL
);

-- ZIP prefixes and coordinates can recur across source rows.
CREATE TABLE olist.geolocation (
    row_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    geolocation_zip_code_prefix varchar(5) NOT NULL,
    geolocation_lat double precision NOT NULL CHECK (geolocation_lat BETWEEN -90 AND 90),
    geolocation_lng double precision NOT NULL CHECK (geolocation_lng BETWEEN -180 AND 180),
    geolocation_city text NOT NULL,
    geolocation_state text NOT NULL
);

CREATE INDEX orders_customer_idx ON olist.orders (customer_id);
CREATE INDEX orders_purchase_timestamp_idx ON olist.orders (order_purchase_timestamp);
CREATE INDEX order_items_product_idx ON olist.order_items (product_id);
CREATE INDEX order_items_seller_idx ON olist.order_items (seller_id);
CREATE INDEX order_reviews_order_idx ON olist.order_reviews (order_id);
CREATE INDEX geolocation_zip_prefix_idx ON olist.geolocation (geolocation_zip_code_prefix);

COMMIT;
