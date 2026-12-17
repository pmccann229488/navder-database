-- Navder Migration 024 Task 5 — Case 45, Session A (transition claim wins)
-- Run in terminal A after case45_setup.sql has completed.
-- Keep this session open; start Session B while the 60-second pause is running.
\set ON_ERROR_STOP on
BEGIN ISOLATION LEVEL READ COMMITTED;

INSERT INTO design.ramp(
  ramp_id,traversal_path_id,name,event_map_id,event_map_version_id,map_component_identity_id,
  from_navigation_level_id,to_navigation_level_id,allow_from_to,allow_to_from,
  from_path_connector_id,to_path_connector_id,endpoint_tolerance_m
) VALUES (
  9900243701,9900243501,'Case 45 concurrent ramp',9900240004,9900240005,9900243005,
  9900241101,9900241102,true,true,9900243401,9900243402,0.05
);

INSERT INTO design.ramp_path_segment(
  event_map_id,event_map_version_id,ramp_id,path_segment_id,sequence_no
) VALUES (9900240004,9900240005,9900243701,9900243601,1);

SELECT 'CASE 45 SESSION A: transition claim is uncommitted; start Session B now' AS instruction;
SELECT pg_sleep(60);
COMMIT;
SELECT 'CASE 45 SESSION A: committed transition claim' AS result;
