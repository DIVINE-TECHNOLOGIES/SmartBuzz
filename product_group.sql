ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS company text,
  ADD COLUMN IF NOT EXISTS garment_type text;

NOTIFY pgrst, 'reload schema';
