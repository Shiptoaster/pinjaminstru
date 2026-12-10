--
-- PostgreSQL database dump
--

\restrict eTFxn0fZmYxGBfXIepfWT3UeTSSJpMrHjiULLkjTzMqclUbgqwQr4jbGqGuSrYB

-- Dumped from database version 17.12
-- Dumped by pg_dump version 18.6

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: public; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA public;


--
-- Name: SCHEMA public; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON SCHEMA public IS 'standard public schema';


--
-- Name: instrument_condition; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.instrument_condition AS ENUM (
    'good',
    'fair',
    'damaged',
    'unknown'
);


--
-- Name: instrument_status; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.instrument_status AS ENUM (
    'available',
    'borrowed',
    'maintenance',
    'deployed'
);


--
-- Name: request_status; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.request_status AS ENUM (
    'pending',
    'approved',
    'rejected'
);


--
-- Name: return_condition; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.return_condition AS ENUM (
    'good',
    'needs_cleaning',
    'damaged'
);


--
-- Name: return_status; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.return_status AS ENUM (
    'pending',
    'approved',
    'rejected'
);


--
-- Name: approve_borrow_request(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.approve_borrow_request(p_request_id integer) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
DECLARE
    v_request public.borrow_requests%ROWTYPE;
    v_unit    public.instruments%ROWTYPE;
BEGIN
    IF NOT public.is_admin() THEN RAISE EXCEPTION 'not_admin'; END IF;

    SELECT * INTO v_request FROM public.borrow_requests
    WHERE request_id = p_request_id FOR UPDATE;

    IF NOT FOUND THEN RAISE EXCEPTION 'request_not_found'; END IF;
    IF v_request.status <> 'pending' THEN RAISE EXCEPTION 'request_not_pending'; END IF;

    SELECT * INTO v_unit FROM public.instruments
    WHERE instrument_id = v_request.instrument_id FOR UPDATE;

    IF v_unit.status <> 'available' THEN RAISE EXCEPTION 'unit_not_available'; END IF;

    UPDATE public.instruments SET status = 'borrowed'
    WHERE instrument_id = v_unit.instrument_id;

    UPDATE public.borrow_requests
    SET status = 'approved', approved_at = now(), processed_by = public.current_admin_id()
    WHERE request_id = p_request_id;
END;
$$;


--
-- Name: approve_return(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.approve_return(p_return_id integer) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
DECLARE
    v_return  public.returns%ROWTYPE;
    v_request public.borrow_requests%ROWTYPE;
    v_unit    public.instruments%ROWTYPE;
BEGIN
    IF NOT public.is_admin() THEN RAISE EXCEPTION 'not_admin'; END IF;

    SELECT * INTO v_return FROM public.returns
    WHERE return_id = p_return_id FOR UPDATE;

    IF NOT FOUND THEN RAISE EXCEPTION 'return_not_found'; END IF;
    IF v_return.status <> 'pending' THEN RAISE EXCEPTION 'return_not_pending'; END IF;

    SELECT * INTO v_request FROM public.borrow_requests
    WHERE request_id = v_return.request_id;

    SELECT * INTO v_unit FROM public.instruments
    WHERE instrument_id = v_request.instrument_id FOR UPDATE;

    IF v_unit.status <> 'borrowed' THEN RAISE EXCEPTION 'unit_not_borrowed'; END IF;

    UPDATE public.instruments
    SET status = CASE WHEN v_return.condition = 'good'
                      THEN 'available'::public.instrument_status
                      ELSE 'maintenance'::public.instrument_status END,
        condition = CASE v_return.condition
                      WHEN 'good'    THEN 'good'::public.instrument_condition
                      WHEN 'damaged' THEN 'damaged'::public.instrument_condition
                      ELSE condition END
    WHERE instrument_id = v_unit.instrument_id;

    UPDATE public.returns
    SET status = 'approved', approved_at = now(), processed_by = public.current_admin_id()
    WHERE return_id = p_return_id;
END;
$$;


--
-- Name: current_admin_id(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.current_admin_id() RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
    SELECT admin_id FROM public.admins WHERE user_id = (SELECT auth.uid());
$$;


--
-- Name: is_admin(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.is_admin() RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
    SELECT EXISTS (
        SELECT 1 FROM public.admins WHERE user_id = (SELECT auth.uid())
    );
$$;


--
-- Name: reject_borrow_request(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.reject_borrow_request(p_request_id integer) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
DECLARE
    v_request public.borrow_requests%ROWTYPE;
BEGIN
    IF NOT public.is_admin() THEN RAISE EXCEPTION 'not_admin'; END IF;

    SELECT * INTO v_request FROM public.borrow_requests
    WHERE request_id = p_request_id FOR UPDATE;

    IF NOT FOUND THEN RAISE EXCEPTION 'request_not_found'; END IF;
    IF v_request.status <> 'pending' THEN RAISE EXCEPTION 'request_not_pending'; END IF;

    UPDATE public.borrow_requests
    SET status = 'rejected', rejected_at = now(), processed_by = public.current_admin_id()
    WHERE request_id = p_request_id;
END;
$$;


--
-- Name: reject_return(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.reject_return(p_return_id integer) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
DECLARE
    v_return public.returns%ROWTYPE;
BEGIN
    IF NOT public.is_admin() THEN RAISE EXCEPTION 'not_admin'; END IF;

    SELECT * INTO v_return FROM public.returns
    WHERE return_id = p_return_id FOR UPDATE;

    IF NOT FOUND THEN RAISE EXCEPTION 'return_not_found'; END IF;
    IF v_return.status <> 'pending' THEN RAISE EXCEPTION 'return_not_pending'; END IF;

    UPDATE public.returns
    SET status = 'rejected', rejected_at = now(), processed_by = public.current_admin_id()
    WHERE return_id = p_return_id;
END;
$$;


--
-- Name: submit_borrow_request(text, text, text, text, text, text, date, date, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.submit_borrow_request(p_instrument_code text, p_borrower_name text, p_borrower_id text, p_borrower_email text, p_borrower_phone text, p_borrower_affiliation text, p_borrow_date date, p_return_date date, p_purpose text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
DECLARE
    v_unit  public.instruments%ROWTYPE;
    v_today date := (now() AT TIME ZONE 'Asia/Jakarta')::date;
    v_id    integer;
BEGIN
    SELECT * INTO v_unit
    FROM public.instruments
    WHERE instrument_code = p_instrument_code
    FOR UPDATE;

    IF NOT FOUND THEN RAISE EXCEPTION 'unit_not_found'; END IF;
    IF v_unit.status <> 'available' THEN RAISE EXCEPTION 'unit_not_available'; END IF;

    IF EXISTS (
        SELECT 1 FROM public.borrow_requests
        WHERE instrument_id = v_unit.instrument_id AND status = 'pending'
    ) THEN
        RAISE EXCEPTION 'unit_has_pending_request';
    END IF;

    IF p_borrow_date < v_today THEN RAISE EXCEPTION 'borrow_date_in_past'; END IF;
    IF p_return_date < p_borrow_date THEN RAISE EXCEPTION 'return_before_borrow'; END IF;
    IF p_return_date > (p_borrow_date + interval '1 year')::date THEN
        RAISE EXCEPTION 'return_too_late';
    END IF;

    INSERT INTO public.borrow_requests (
        instrument_id, borrower_name, borrower_id, borrower_email, borrower_phone,
        borrower_affiliation, borrow_date, planned_return_date, purpose
    ) VALUES (
        v_unit.instrument_id, btrim(p_borrower_name), btrim(p_borrower_id),
        btrim(p_borrower_email), btrim(p_borrower_phone), btrim(p_borrower_affiliation),
        p_borrow_date, p_return_date, btrim(p_purpose)
    )
    RETURNING request_id INTO v_id;

    RETURN v_id;
END;
$$;


--
-- Name: submit_return(text, text, date, public.return_condition, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.submit_return(p_instrument_code text, p_borrower_id text, p_actual_return_date date, p_condition public.return_condition, p_notes text DEFAULT NULL::text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
DECLARE
    v_unit    public.instruments%ROWTYPE;
    v_request public.borrow_requests%ROWTYPE;
    v_today   date := (now() AT TIME ZONE 'Asia/Jakarta')::date;
    v_id      integer;
BEGIN
    SELECT * INTO v_unit
    FROM public.instruments
    WHERE instrument_code = p_instrument_code
    FOR UPDATE;

    IF NOT FOUND THEN RAISE EXCEPTION 'unit_not_found'; END IF;
    IF v_unit.status <> 'borrowed' THEN RAISE EXCEPTION 'unit_not_borrowed'; END IF;

    SELECT * INTO v_request
    FROM public.borrow_requests
    WHERE instrument_id = v_unit.instrument_id AND status = 'approved'
    ORDER BY request_id DESC
    LIMIT 1;

    IF NOT FOUND THEN RAISE EXCEPTION 'request_not_found'; END IF;
    IF v_request.borrower_id <> btrim(p_borrower_id) THEN
        RAISE EXCEPTION 'borrower_mismatch';
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.returns
        WHERE request_id = v_request.request_id AND status IN ('pending', 'approved')
    ) THEN
        RAISE EXCEPTION 'return_already_submitted';
    END IF;

    IF p_actual_return_date > v_today THEN RAISE EXCEPTION 'return_date_in_future'; END IF;
    IF p_actual_return_date < v_request.borrow_date THEN
        RAISE EXCEPTION 'return_before_borrow';
    END IF;

    INSERT INTO public.returns (request_id, actual_return_date, condition, notes)
    VALUES (v_request.request_id, p_actual_return_date, p_condition, NULLIF(btrim(p_notes), ''))
    RETURNING return_id INTO v_id;

    RETURN v_id;
END;
$$;


--
-- Name: touch_updated_at(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.touch_updated_at() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO ''
    AS $$
BEGIN
    NEW.updated_at := now();
    RETURN NEW;
END;
$$;


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: admins; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.admins (
    admin_id integer NOT NULL,
    username character varying(50) NOT NULL,
    password_hash character varying(100),
    full_name character varying(100),
    user_id uuid
);
ALTER TABLE ONLY public.admins ALTER COLUMN admin_id SET (pg_attver=134276368);
ALTER TABLE ONLY public.admins ALTER COLUMN username SET (pg_attver=134276368);
ALTER TABLE ONLY public.admins ALTER COLUMN password_hash SET (pg_attver=134276368);
ALTER TABLE ONLY public.admins ALTER COLUMN full_name SET (pg_attver=134276368);
ALTER TABLE ONLY public.admins ALTER COLUMN user_id SET (pg_attver=486798072);


--
-- Name: admins_admin_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.admins_admin_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: admins_admin_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.admins_admin_id_seq OWNED BY public.admins.admin_id;


--
-- Name: borrow_requests; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.borrow_requests (
    request_id integer NOT NULL,
    instrument_id integer NOT NULL,
    borrower_name character varying(100) NOT NULL,
    borrower_id character varying(30) NOT NULL,
    borrower_email character varying(100) NOT NULL,
    borrower_phone character varying(20) NOT NULL,
    borrower_affiliation character varying(100) NOT NULL,
    borrow_date date NOT NULL,
    planned_return_date date NOT NULL,
    purpose text NOT NULL,
    status public.request_status DEFAULT 'pending'::public.request_status NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    processed_by integer,
    approved_at timestamp with time zone,
    rejected_at timestamp with time zone,
    CONSTRAINT borrow_requests_borrower_id_chk CHECK (((borrower_id)::text ~ '^[0-9]+$'::text)),
    CONSTRAINT borrow_requests_dates_chk CHECK ((planned_return_date >= borrow_date)),
    CONSTRAINT borrow_requests_email_chk CHECK (((borrower_email)::text ~* '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]{2,}$'::text)),
    CONSTRAINT borrow_requests_max_1y_chk CHECK ((planned_return_date <= ((borrow_date + '1 year'::interval))::date)),
    CONSTRAINT borrow_requests_phone_chk CHECK (((borrower_phone)::text ~ '^[0-9]{8,15}$'::text))
);
ALTER TABLE ONLY public.borrow_requests ALTER COLUMN request_id SET (pg_attver=134306720);
ALTER TABLE ONLY public.borrow_requests ALTER COLUMN instrument_id SET (pg_attver=134306720);
ALTER TABLE ONLY public.borrow_requests ALTER COLUMN borrower_name SET (pg_attver=134306720);
ALTER TABLE ONLY public.borrow_requests ALTER COLUMN borrower_id SET (pg_attver=134306720);
ALTER TABLE ONLY public.borrow_requests ALTER COLUMN borrower_email SET (pg_attver=134306720);
ALTER TABLE ONLY public.borrow_requests ALTER COLUMN borrower_phone SET (pg_attver=134306720);
ALTER TABLE ONLY public.borrow_requests ALTER COLUMN borrower_affiliation SET (pg_attver=134306720);
ALTER TABLE ONLY public.borrow_requests ALTER COLUMN borrow_date SET (pg_attver=134306720);
ALTER TABLE ONLY public.borrow_requests ALTER COLUMN planned_return_date SET (pg_attver=134306720);
ALTER TABLE ONLY public.borrow_requests ALTER COLUMN purpose SET (pg_attver=134306720);
ALTER TABLE ONLY public.borrow_requests ALTER COLUMN status SET (pg_attver=134306720);
ALTER TABLE ONLY public.borrow_requests ALTER COLUMN created_at SET (pg_attver=134306720);
ALTER TABLE ONLY public.borrow_requests ALTER COLUMN processed_by SET (pg_attver=134306720);
ALTER TABLE ONLY public.borrow_requests ALTER COLUMN approved_at SET (pg_attver=486641728);
ALTER TABLE ONLY public.borrow_requests ALTER COLUMN rejected_at SET (pg_attver=486645216);


--
-- Name: borrow_requests_request_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.borrow_requests_request_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: borrow_requests_request_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.borrow_requests_request_id_seq OWNED BY public.borrow_requests.request_id;


--
-- Name: categories; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.categories (
    category_id integer NOT NULL,
    category_code character(3) NOT NULL,
    category_name character varying(80) NOT NULL
);
ALTER TABLE ONLY public.categories ALTER COLUMN category_id SET (pg_attver=134340784);
ALTER TABLE ONLY public.categories ALTER COLUMN category_code SET (pg_attver=134340784);
ALTER TABLE ONLY public.categories ALTER COLUMN category_name SET (pg_attver=134340784);


--
-- Name: categories_category_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.categories_category_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: categories_category_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.categories_category_id_seq OWNED BY public.categories.category_id;


--
-- Name: instruments; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.instruments (
    instrument_id integer NOT NULL,
    instrument_code character varying(20) NOT NULL,
    inventory_no character varying(30),
    instrument_name character varying(150) NOT NULL,
    category_id integer NOT NULL,
    "position" character varying(40),
    condition public.instrument_condition DEFAULT 'unknown'::public.instrument_condition NOT NULL,
    status public.instrument_status DEFAULT 'available'::public.instrument_status NOT NULL,
    notes text,
    brand character varying(60),
    model character varying(60),
    acquisition_year smallint,
    location_id integer,
    has_manual boolean DEFAULT false NOT NULL,
    image_url character varying(255),
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    generic_name character varying(80),
    description text,
    CONSTRAINT instruments_year_chk CHECK (((acquisition_year IS NULL) OR ((acquisition_year >= 1950) AND (acquisition_year <= 2100))))
);
ALTER TABLE ONLY public.instruments ALTER COLUMN instrument_id SET (pg_attver=134364128);
ALTER TABLE ONLY public.instruments ALTER COLUMN instrument_code SET (pg_attver=134364128);
ALTER TABLE ONLY public.instruments ALTER COLUMN inventory_no SET (pg_attver=134364128);
ALTER TABLE ONLY public.instruments ALTER COLUMN instrument_name SET (pg_attver=134364128);
ALTER TABLE ONLY public.instruments ALTER COLUMN category_id SET (pg_attver=134364128);
ALTER TABLE ONLY public.instruments ALTER COLUMN "position" SET (pg_attver=134364128);
ALTER TABLE ONLY public.instruments ALTER COLUMN condition SET (pg_attver=134364128);
ALTER TABLE ONLY public.instruments ALTER COLUMN status SET (pg_attver=134364128);
ALTER TABLE ONLY public.instruments ALTER COLUMN notes SET (pg_attver=134364128);
ALTER TABLE ONLY public.instruments ALTER COLUMN brand SET (pg_attver=486580136);
ALTER TABLE ONLY public.instruments ALTER COLUMN model SET (pg_attver=486580904);
ALTER TABLE ONLY public.instruments ALTER COLUMN acquisition_year SET (pg_attver=486581648);
ALTER TABLE ONLY public.instruments ALTER COLUMN location_id SET (pg_attver=486582400);
ALTER TABLE ONLY public.instruments ALTER COLUMN has_manual SET (pg_attver=486583144);
ALTER TABLE ONLY public.instruments ALTER COLUMN image_url SET (pg_attver=486587776);
ALTER TABLE ONLY public.instruments ALTER COLUMN created_at SET (pg_attver=486588544);
ALTER TABLE ONLY public.instruments ALTER COLUMN updated_at SET (pg_attver=486590680);
ALTER TABLE ONLY public.instruments ALTER COLUMN generic_name SET (pg_attver=486778200);
ALTER TABLE ONLY public.instruments ALTER COLUMN description SET (pg_attver=486778952);


--
-- Name: instruments_instrument_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.instruments_instrument_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: instruments_instrument_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.instruments_instrument_id_seq OWNED BY public.instruments.instrument_id;


--
-- Name: locations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.locations (
    location_id integer NOT NULL,
    location_code character varying(10) NOT NULL,
    location_name character varying(80) NOT NULL
);
ALTER TABLE ONLY public.locations ALTER COLUMN location_id SET (pg_attver=134390600);
ALTER TABLE ONLY public.locations ALTER COLUMN location_code SET (pg_attver=134390600);
ALTER TABLE ONLY public.locations ALTER COLUMN location_name SET (pg_attver=134390600);


--
-- Name: locations_location_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.locations_location_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: locations_location_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.locations_location_id_seq OWNED BY public.locations.location_id;


--
-- Name: returns; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.returns (
    return_id integer NOT NULL,
    request_id integer NOT NULL,
    actual_return_date date NOT NULL,
    condition public.return_condition NOT NULL,
    notes text,
    status public.return_status DEFAULT 'pending'::public.return_status NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    processed_by integer,
    approved_at timestamp with time zone,
    rejected_at timestamp with time zone
);
ALTER TABLE ONLY public.returns ALTER COLUMN return_id SET (pg_attver=134406368);
ALTER TABLE ONLY public.returns ALTER COLUMN request_id SET (pg_attver=134406368);
ALTER TABLE ONLY public.returns ALTER COLUMN actual_return_date SET (pg_attver=134406368);
ALTER TABLE ONLY public.returns ALTER COLUMN condition SET (pg_attver=134406368);
ALTER TABLE ONLY public.returns ALTER COLUMN notes SET (pg_attver=134406368);
ALTER TABLE ONLY public.returns ALTER COLUMN status SET (pg_attver=134406368);
ALTER TABLE ONLY public.returns ALTER COLUMN created_at SET (pg_attver=134406368);
ALTER TABLE ONLY public.returns ALTER COLUMN processed_by SET (pg_attver=134406368);
ALTER TABLE ONLY public.returns ALTER COLUMN approved_at SET (pg_attver=486671616);
ALTER TABLE ONLY public.returns ALTER COLUMN rejected_at SET (pg_attver=486674952);


--
-- Name: returns_return_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.returns_return_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: returns_return_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.returns_return_id_seq OWNED BY public.returns.return_id;


--
-- Name: station_observations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.station_observations (
    observation_id bigint NOT NULL,
    station_id integer NOT NULL,
    observed_at timestamp with time zone NOT NULL,
    temperature_c numeric(4,1),
    wind_speed_ms numeric(5,1),
    wind_direction_deg smallint,
    rainfall_mm numeric(6,1),
    humidity_pct smallint,
    CONSTRAINT station_observations_humidity_pct_check CHECK (((humidity_pct >= 0) AND (humidity_pct <= 100))),
    CONSTRAINT station_observations_rainfall_mm_check CHECK ((rainfall_mm >= (0)::numeric)),
    CONSTRAINT station_observations_wind_direction_deg_check CHECK (((wind_direction_deg >= 0) AND (wind_direction_deg <= 360))),
    CONSTRAINT station_observations_wind_speed_ms_check CHECK ((wind_speed_ms >= (0)::numeric))
);
ALTER TABLE ONLY public.station_observations ALTER COLUMN observation_id SET (pg_attver=486829688);
ALTER TABLE ONLY public.station_observations ALTER COLUMN station_id SET (pg_attver=486829688);
ALTER TABLE ONLY public.station_observations ALTER COLUMN observed_at SET (pg_attver=486829688);
ALTER TABLE ONLY public.station_observations ALTER COLUMN temperature_c SET (pg_attver=486829688);
ALTER TABLE ONLY public.station_observations ALTER COLUMN wind_speed_ms SET (pg_attver=486829688);
ALTER TABLE ONLY public.station_observations ALTER COLUMN wind_direction_deg SET (pg_attver=486829688);
ALTER TABLE ONLY public.station_observations ALTER COLUMN rainfall_mm SET (pg_attver=486829688);
ALTER TABLE ONLY public.station_observations ALTER COLUMN humidity_pct SET (pg_attver=486829688);


--
-- Name: station_latest_observation; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.station_latest_observation WITH (security_invoker='true') AS
 SELECT DISTINCT ON (station_id) observation_id,
    station_id,
    observed_at,
    temperature_c,
    wind_speed_ms,
    wind_direction_deg,
    rainfall_mm,
    humidity_pct
   FROM public.station_observations
  ORDER BY station_id, observed_at DESC;


--
-- Name: station_observations_observation_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.station_observations ALTER COLUMN observation_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.station_observations_observation_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: stations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.stations (
    station_id integer NOT NULL,
    station_code character varying(20) NOT NULL,
    station_name character varying(100) NOT NULL,
    latitude numeric(9,6) NOT NULL,
    longitude numeric(9,6) NOT NULL,
    instrument_id integer
);
ALTER TABLE ONLY public.stations ALTER COLUMN station_id SET (pg_attver=134431416);
ALTER TABLE ONLY public.stations ALTER COLUMN station_code SET (pg_attver=134431416);
ALTER TABLE ONLY public.stations ALTER COLUMN station_name SET (pg_attver=134431416);
ALTER TABLE ONLY public.stations ALTER COLUMN latitude SET (pg_attver=134431416);
ALTER TABLE ONLY public.stations ALTER COLUMN longitude SET (pg_attver=134431416);
ALTER TABLE ONLY public.stations ALTER COLUMN instrument_id SET (pg_attver=134431416);


--
-- Name: stations_station_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.stations_station_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: stations_station_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.stations_station_id_seq OWNED BY public.stations.station_id;


--
-- Name: admins admin_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.admins ALTER COLUMN admin_id SET DEFAULT nextval('public.admins_admin_id_seq'::regclass);


--
-- Name: borrow_requests request_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.borrow_requests ALTER COLUMN request_id SET DEFAULT nextval('public.borrow_requests_request_id_seq'::regclass);


--
-- Name: categories category_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.categories ALTER COLUMN category_id SET DEFAULT nextval('public.categories_category_id_seq'::regclass);


--
-- Name: instruments instrument_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.instruments ALTER COLUMN instrument_id SET DEFAULT nextval('public.instruments_instrument_id_seq'::regclass);


--
-- Name: locations location_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.locations ALTER COLUMN location_id SET DEFAULT nextval('public.locations_location_id_seq'::regclass);


--
-- Name: returns return_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.returns ALTER COLUMN return_id SET DEFAULT nextval('public.returns_return_id_seq'::regclass);


--
-- Name: stations station_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.stations ALTER COLUMN station_id SET DEFAULT nextval('public.stations_station_id_seq'::regclass);


--
-- Name: admins admins_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.admins
    ADD CONSTRAINT admins_pkey PRIMARY KEY (admin_id);


--
-- Name: admins admins_user_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.admins
    ADD CONSTRAINT admins_user_id_key UNIQUE (user_id);


--
-- Name: admins admins_username_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.admins
    ADD CONSTRAINT admins_username_key UNIQUE (username);


--
-- Name: borrow_requests borrow_requests_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.borrow_requests
    ADD CONSTRAINT borrow_requests_pkey PRIMARY KEY (request_id);


--
-- Name: categories categories_code_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.categories
    ADD CONSTRAINT categories_code_key UNIQUE (category_code);


--
-- Name: categories categories_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.categories
    ADD CONSTRAINT categories_pkey PRIMARY KEY (category_id);


--
-- Name: instruments instruments_code_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.instruments
    ADD CONSTRAINT instruments_code_key UNIQUE (instrument_code);


--
-- Name: instruments instruments_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.instruments
    ADD CONSTRAINT instruments_pkey PRIMARY KEY (instrument_id);


--
-- Name: locations locations_code_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.locations
    ADD CONSTRAINT locations_code_key UNIQUE (location_code);


--
-- Name: locations locations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.locations
    ADD CONSTRAINT locations_pkey PRIMARY KEY (location_id);


--
-- Name: returns returns_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.returns
    ADD CONSTRAINT returns_pkey PRIMARY KEY (return_id);


--
-- Name: station_observations station_observations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.station_observations
    ADD CONSTRAINT station_observations_pkey PRIMARY KEY (observation_id);


--
-- Name: station_observations station_observations_station_id_observed_at_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.station_observations
    ADD CONSTRAINT station_observations_station_id_observed_at_key UNIQUE (station_id, observed_at);


--
-- Name: stations stations_code_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.stations
    ADD CONSTRAINT stations_code_key UNIQUE (station_code);


--
-- Name: stations stations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.stations
    ADD CONSTRAINT stations_pkey PRIMARY KEY (station_id);


--
-- Name: borrow_requests_one_pending_per_unit; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX borrow_requests_one_pending_per_unit ON public.borrow_requests USING btree (instrument_id) WHERE (status = 'pending'::public.request_status);


--
-- Name: borrow_requests_status_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX borrow_requests_status_idx ON public.borrow_requests USING btree (status, created_at DESC);


--
-- Name: instruments_category_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX instruments_category_idx ON public.instruments USING btree (category_id);


--
-- Name: instruments_generic_name_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX instruments_generic_name_idx ON public.instruments USING btree (generic_name);


--
-- Name: instruments_status_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX instruments_status_idx ON public.instruments USING btree (status);


--
-- Name: returns_one_open_per_request; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX returns_one_open_per_request ON public.returns USING btree (request_id) WHERE (status = ANY (ARRAY['pending'::public.return_status, 'approved'::public.return_status]));


--
-- Name: returns_status_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX returns_status_idx ON public.returns USING btree (status, created_at DESC);


--
-- Name: station_observations_latest_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX station_observations_latest_idx ON public.station_observations USING btree (station_id, observed_at DESC);


--
-- Name: instruments instruments_touch_updated_at; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER instruments_touch_updated_at BEFORE UPDATE ON public.instruments FOR EACH ROW EXECUTE FUNCTION public.touch_updated_at();


--
-- Name: admins admins_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.admins
    ADD CONSTRAINT admins_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE SET NULL;


--
-- Name: borrow_requests borrow_requests_instrument_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.borrow_requests
    ADD CONSTRAINT borrow_requests_instrument_fk FOREIGN KEY (instrument_id) REFERENCES public.instruments(instrument_id);


--
-- Name: borrow_requests borrow_requests_processed_by_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.borrow_requests
    ADD CONSTRAINT borrow_requests_processed_by_fk FOREIGN KEY (processed_by) REFERENCES public.admins(admin_id) ON DELETE SET NULL;


--
-- Name: instruments instruments_category_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.instruments
    ADD CONSTRAINT instruments_category_fk FOREIGN KEY (category_id) REFERENCES public.categories(category_id);


--
-- Name: instruments instruments_location_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.instruments
    ADD CONSTRAINT instruments_location_fk FOREIGN KEY (location_id) REFERENCES public.locations(location_id) ON DELETE SET NULL;


--
-- Name: returns returns_processed_by_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.returns
    ADD CONSTRAINT returns_processed_by_fk FOREIGN KEY (processed_by) REFERENCES public.admins(admin_id) ON DELETE SET NULL;


--
-- Name: returns returns_request_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.returns
    ADD CONSTRAINT returns_request_fk FOREIGN KEY (request_id) REFERENCES public.borrow_requests(request_id);


--
-- Name: station_observations station_observations_station_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.station_observations
    ADD CONSTRAINT station_observations_station_id_fkey FOREIGN KEY (station_id) REFERENCES public.stations(station_id) ON DELETE CASCADE;


--
-- Name: stations stations_instrument_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.stations
    ADD CONSTRAINT stations_instrument_fk FOREIGN KEY (instrument_id) REFERENCES public.instruments(instrument_id) ON DELETE SET NULL;


--
-- Name: categories admin manages categories; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "admin manages categories" ON public.categories TO authenticated USING (( SELECT public.is_admin() AS is_admin)) WITH CHECK (( SELECT public.is_admin() AS is_admin));


--
-- Name: instruments admin manages instruments; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "admin manages instruments" ON public.instruments TO authenticated USING (( SELECT public.is_admin() AS is_admin)) WITH CHECK (( SELECT public.is_admin() AS is_admin));


--
-- Name: locations admin manages locations; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "admin manages locations" ON public.locations TO authenticated USING (( SELECT public.is_admin() AS is_admin)) WITH CHECK (( SELECT public.is_admin() AS is_admin));


--
-- Name: station_observations admin manages station_observations; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "admin manages station_observations" ON public.station_observations TO authenticated USING (( SELECT public.is_admin() AS is_admin)) WITH CHECK (( SELECT public.is_admin() AS is_admin));


--
-- Name: stations admin manages stations; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "admin manages stations" ON public.stations TO authenticated USING (( SELECT public.is_admin() AS is_admin)) WITH CHECK (( SELECT public.is_admin() AS is_admin));


--
-- Name: borrow_requests admin reads borrow_requests; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "admin reads borrow_requests" ON public.borrow_requests FOR SELECT TO authenticated USING (( SELECT public.is_admin() AS is_admin));


--
-- Name: admins admin reads own row; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "admin reads own row" ON public.admins FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));


--
-- Name: returns admin reads returns; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "admin reads returns" ON public.returns FOR SELECT TO authenticated USING (( SELECT public.is_admin() AS is_admin));


--
-- Name: admins; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.admins ENABLE ROW LEVEL SECURITY;

--
-- Name: borrow_requests; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.borrow_requests ENABLE ROW LEVEL SECURITY;

--
-- Name: categories; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.categories ENABLE ROW LEVEL SECURITY;

--
-- Name: instruments; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.instruments ENABLE ROW LEVEL SECURITY;

--
-- Name: locations; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.locations ENABLE ROW LEVEL SECURITY;

--
-- Name: categories public read; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "public read" ON public.categories FOR SELECT TO anon USING (true);


--
-- Name: instruments public read; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "public read" ON public.instruments FOR SELECT TO anon USING (true);


--
-- Name: locations public read; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "public read" ON public.locations FOR SELECT TO anon USING (true);


--
-- Name: categories public read categories; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "public read categories" ON public.categories FOR SELECT TO authenticated, anon USING (true);


--
-- Name: instruments public read instruments; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "public read instruments" ON public.instruments FOR SELECT TO authenticated, anon USING (true);


--
-- Name: locations public read locations; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "public read locations" ON public.locations FOR SELECT TO authenticated, anon USING (true);


--
-- Name: station_observations public read station_observations; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "public read station_observations" ON public.station_observations FOR SELECT TO authenticated, anon USING (true);


--
-- Name: stations public read stations; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "public read stations" ON public.stations FOR SELECT TO authenticated, anon USING (true);


--
-- Name: returns; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.returns ENABLE ROW LEVEL SECURITY;

--
-- Name: station_observations; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.station_observations ENABLE ROW LEVEL SECURITY;

--
-- Name: stations; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.stations ENABLE ROW LEVEL SECURITY;

--
-- Name: borrow_requests submit borrow request; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "submit borrow request" ON public.borrow_requests FOR INSERT TO authenticated, anon WITH CHECK (((status = 'pending'::public.request_status) AND (processed_by IS NULL) AND (planned_return_date >= borrow_date) AND (EXISTS ( SELECT 1
   FROM public.instruments i
  WHERE ((i.instrument_id = borrow_requests.instrument_id) AND (i.status = 'available'::public.instrument_status))))));


--
-- Name: returns submit return; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "submit return" ON public.returns FOR INSERT TO authenticated, anon WITH CHECK (((status = 'pending'::public.return_status) AND (processed_by IS NULL)));


--
-- PostgreSQL database dump complete
--

\unrestrict eTFxn0fZmYxGBfXIepfWT3UeTSSJpMrHjiULLkjTzMqclUbgqwQr4jbGqGuSrYB

