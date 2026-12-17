-- Post-migration verification. Run only on navder_migration_test or navder.
\set ON_ERROR_STOP on
DO $verify$
DECLARE missing text[]:=ARRAY[]::text[];
BEGIN
 IF current_database() NOT IN ('navder_migration_test', 'navder') THEN
    RAISE EXCEPTION
        'Verification restricted to navder_migration_test and navder; current DB=%',
        current_database();
END IF;
 IF to_regclass('design.asset_category') IS NULL THEN missing:=array_append(missing,'design.asset_category'); END IF;
 IF to_regclass('design.asset') IS NULL THEN missing:=array_append(missing,'design.asset'); END IF;
 IF to_regclass('design.asset_representation') IS NULL THEN missing:=array_append(missing,'design.asset_representation'); END IF;
 IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='design' AND table_name='poi' AND column_name='asset_id' AND data_type='bigint' AND is_nullable='YES') THEN missing:=array_append(missing,'nullable bigint poi.asset_id'); END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='design.poi'::regclass AND conname='poi_asset_fk') THEN missing:=array_append(missing,'poi_asset_fk'); END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname='design' AND indexname='poi_asset_id_idx') THEN missing:=array_append(missing,'poi_asset_id_idx'); END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname='design' AND indexname='asset_representation_one_current_uq') THEN missing:=array_append(missing,'asset_representation_one_current_uq'); END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid='design.poi'::regclass AND tgname='event_map_version_content_guard' AND NOT tgisinternal) THEN missing:=array_append(missing,'existing POI content guard'); END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid='design.poi'::regclass AND tgname='poi_version_ownership_guard' AND NOT tgisinternal) THEN missing:=array_append(missing,'existing POI ownership guard'); END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid='design.asset'::regclass AND tgname='asset_identity_guard') THEN missing:=array_append(missing,'asset_identity_guard'); END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid='design.asset_representation'::regclass AND tgname='asset_representation_guard') THEN missing:=array_append(missing,'asset_representation_guard'); END IF;
 IF cardinality(missing)>0 THEN RAISE EXCEPTION 'Migration 022 verification failed: %',array_to_string(missing,', '); END IF;
 IF (SELECT count(*) FROM design.asset_category WHERE is_active)<>8 THEN RAISE EXCEPTION 'Expected eight active seeded categories'; END IF;
 IF EXISTS (SELECT 1 FROM design.poi WHERE asset_id IS NOT NULL) THEN RAISE EXCEPTION 'Existing POIs unexpectedly assigned an asset'; END IF;
END;
$verify$;
SELECT current_database() AS database_name, current_user AS database_user, now() AS verified_at;
SELECT asset_category_id,code,name,is_active FROM design.asset_category ORDER BY code;
SELECT table_name,column_name,data_type,is_nullable,column_default FROM information_schema.columns
 WHERE table_schema='design' AND (table_name IN ('asset_category','asset','asset_representation') OR (table_name='poi' AND column_name='asset_id')) ORDER BY table_name,ordinal_position;
SELECT conrelid::regclass AS table_name,conname,contype,pg_get_constraintdef(oid) AS definition FROM pg_constraint
 WHERE connamespace='design'::regnamespace AND conrelid IN ('design.asset_category'::regclass,'design.asset'::regclass,'design.asset_representation'::regclass,'design.poi'::regclass)
AND (conrelid<>'design.poi'::regclass OR conname='poi_asset_fk')
ORDER BY conrelid::regclass::text, conname;
SELECT schemaname,tablename,indexname,indexdef FROM pg_indexes WHERE schemaname='design' AND tablename IN ('asset_category','asset','asset_representation','poi') ORDER BY tablename,indexname;
SELECT c.relname AS table_name,t.tgname AS trigger_name,pg_get_triggerdef(t.oid) AS trigger_definition FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='design' AND c.relname IN ('asset','asset_representation','poi') AND NOT t.tgisinternal ORDER BY c.relname,t.tgname;
