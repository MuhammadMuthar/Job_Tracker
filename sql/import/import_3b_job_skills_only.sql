-- =============================================================================
--  Finish an interrupted import: step 5 of import_3_transform.sql only.
--  Adds job_skills rows for postings that are already in job_postings, from the
--  staging table stg_job_skills, in small batches (2,000 staging rows each).
--  Safe to re-run (INSERT IGNORE on the primary key). Needs stg_job_skills and
--  the skills table already filled. Used for the small shared Railway volume.
-- =============================================================================
SET NAMES utf8mb4;
DROP PROCEDURE IF EXISTS sp_import_job_skills_only;
DELIMITER $$
CREATE PROCEDURE sp_import_job_skills_only(IN p_batch INT UNSIGNED)
MODIFIES SQL DATA
BEGIN
    DECLARE v_platform SMALLINT UNSIGNED;
    DECLARE v_from     INT UNSIGNED;
    DECLARE v_max      INT UNSIGNED;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;
    SET v_platform = (SELECT platform_id FROM platforms WHERE name = 'LinkedIn');
    SELECT MIN(stg_id), MAX(stg_id) INTO v_from, v_max FROM stg_job_skills;
    WHILE v_from <= v_max DO
        START TRANSACTION;
            INSERT IGNORE INTO job_skills (job_id, skill_id, is_required)
            SELECT jp.job_id, sk.skill_id, TRUE
              FROM stg_job_skills s
              JOIN job_postings jp ON jp.platform_id  = v_platform
                                  AND jp.external_ref = s.external_ref,
                   JSON_TABLE(
                       CONCAT('["', REPLACE(REPLACE(REPLACE(
                           REGEXP_REPLACE(COALESCE(s.job_skills, ''), '[[:cntrl:]]', ' '),
                           '\\', '\\\\'), '"', '\\"'), ',', '","'), '"]'),
                       '$[*]' COLUMNS (skill VARCHAR(1000) PATH '$')) AS jt
              JOIN skills sk ON sk.name = TRIM(jt.skill)
             WHERE s.stg_id BETWEEN v_from AND v_from + p_batch - 1
               AND CHAR_LENGTH(TRIM(jt.skill)) BETWEEN 1 AND 100;
        COMMIT;
        SET v_from = v_from + p_batch;
    END WHILE;
    SELECT (SELECT COUNT(*) FROM job_postings WHERE platform_id = v_platform) AS linkedin_postings,
           (SELECT COUNT(*) FROM job_skills) AS job_skills_now;
END$$
DELIMITER ;
CALL sp_import_job_skills_only(2000);
DROP PROCEDURE sp_import_job_skills_only;
