BEGIN;

ALTER TABLE public.stock_movements
ADD COLUMN IF NOT EXISTS receipt_id uuid,
ADD COLUMN IF NOT EXISTS receipt_ref text,
ADD COLUMN IF NOT EXISTS receipt_label text;

CREATE INDEX IF NOT EXISTS stock_receipt_lookup
ON public.stock_movements(user_id, receipt_id);

CREATE TABLE IF NOT EXISTS public.stock_receipt_requests (
    user_id uuid NOT NULL,
    receipt_id uuid NOT NULL,
    payload jsonb NOT NULL,
    PRIMARY KEY (user_id, receipt_id)
);

ALTER TABLE public.stock_receipt_requests
ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.stock_receipt_requests
FROM public, anon, authenticated;

-- MULTIPLE PRODUCT STOCK ENTRY

CREATE OR REPLACE FUNCTION public.receive_delivery(
    p_id uuid,
    p_source text,
    p_date date,
    p_ref text,
    p_notes text,
    p_lines jsonb
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $function$
DECLARE
    owner_id uuid := public.effective_owner_id();
    item jsonb;
    pid uuid;
    vid uuid;
    qty integer;
    label text;
    vname text;

    request_data jsonb := jsonb_build_array(
        p_source,
        p_date,
        p_ref,
        p_notes,
        p_lines
    );

    previous jsonb;

BEGIN

    IF auth.uid() IS NULL OR owner_id IS NULL THEN
        RAISE EXCEPTION 'Sign in first';
    END IF;

    IF p_id IS NULL
       OR NULLIF(TRIM(p_source), '') IS NULL
       OR p_date IS NULL
       OR jsonb_typeof(p_lines) IS DISTINCT FROM 'array'
       OR jsonb_array_length(p_lines) = 0
    THEN
        RAISE EXCEPTION
        'Enter a supplier, date and at least one item';
    END IF;

    PERFORM pg_advisory_xact_lock(
        hashtextextended(owner_id::text, 0)
    );

    SELECT payload
    INTO previous
    FROM public.stock_receipt_requests
    WHERE user_id = owner_id
    AND receipt_id = p_id;

    IF FOUND THEN

        IF previous <> request_data THEN
            RAISE EXCEPTION
            'Delivery already saved. Refresh stock history.';
        END IF;

        RETURN p_id;

    END IF;

    INSERT INTO public.stock_receipt_requests (
        user_id,
        receipt_id,
        payload
    )
    VALUES (
        owner_id,
        p_id,
        request_data
    );

    FOR item IN
        SELECT value
        FROM jsonb_array_elements(p_lines)
    LOOP

        pid := (item->>'product_id')::uuid;
        vid := NULLIF(item->>'variant_id', '')::uuid;
        qty := (item->>'quantity')::integer;

        IF qty IS NULL OR qty < 1 THEN
            RAISE EXCEPTION
            'Use positive whole quantities';
        END IF;

        SELECT concat_ws(
            ' - ',
            name,
            NULLIF(sku, ''),
            NULLIF(size, '')
        )
        INTO label
        FROM public.products
        WHERE id = pid
        AND user_id = owner_id
        FOR UPDATE;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'Product unavailable';
        END IF;

        IF vid IS NOT NULL THEN

            UPDATE public.product_variants
            SET stock_qty = stock_qty + qty
            WHERE id = vid
            AND product_id = pid
            AND user_id = owner_id
            RETURNING name INTO vname;

            IF NOT FOUND THEN
                RAISE EXCEPTION
                'Variant unavailable for %', label;
            END IF;

            label := concat_ws(' - ', label, vname);

        ELSIF EXISTS (
            SELECT 1
            FROM public.product_variants
            WHERE product_id = pid
            AND user_id = owner_id
        ) THEN

            RAISE EXCEPTION
            'Select a variant for %', label;

        END IF;

        UPDATE public.products
        SET stock_qty = stock_qty + qty
        WHERE id = pid
        AND user_id = owner_id;

        INSERT INTO public.stock_movements (
            user_id,
            product_id,
            variant_id,
            quantity,
            movement_type,
            source,
            received_date,
            notes,
            receipt_id,
            receipt_ref,
            receipt_label
        )
        VALUES (
            owner_id,
            pid,
            vid,
            qty,
            'receive',
            TRIM(p_source),
            p_date,
            p_notes,
            p_id,
            p_ref,
            label
        );

    END LOOP;

    RETURN p_id;

END;
$function$;


-- EDIT DELIVERY ITEMS

CREATE OR REPLACE FUNCTION public.edit_delivery_line(
    entry_id uuid,
    changes jsonb
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $function$
DECLARE

    owner_id uuid := public.effective_owner_id();
    batch uuid;

BEGIN

    IF auth.uid() IS NULL OR owner_id IS NULL THEN
        RAISE EXCEPTION 'Sign in first';
    END IF;

    PERFORM pg_advisory_xact_lock(
        hashtextextended(owner_id::text, 0)
    );

    SELECT receipt_id
    INTO batch
    FROM public.stock_movements
    WHERE user_id = owner_id
    AND id = entry_id
    FOR UPDATE;

    IF batch IS NULL
       OR NULLIF(TRIM(changes->>'source'), '') IS NULL
    THEN
        RAISE EXCEPTION 'Check delivery and supplier';
    END IF;

    PERFORM public.correct_receipt(
        entry_id,
        changes
    );

    UPDATE public.stock_movements
    SET
        source = changes->>'source',
        received_date = (changes->>'received_date')::date,
        notes = changes->>'notes',
        receipt_ref = changes->>'reference'
    WHERE receipt_id = batch
    AND user_id = owner_id;

END;
$function$;


-- FUNCTION PERMISSIONS

REVOKE ALL ON FUNCTION public.receive_delivery(
    uuid, text, date, text, text, jsonb
) FROM public;

REVOKE ALL ON FUNCTION public.edit_delivery_line(
    uuid, jsonb
) FROM public;

GRANT EXECUTE ON FUNCTION public.receive_delivery(
    uuid, text, date, text, text, jsonb
) TO authenticated;

GRANT EXECUTE ON FUNCTION public.edit_delivery_line(
    uuid, jsonb
) TO authenticated;

NOTIFY pgrst, 'reload schema';

COMMIT;