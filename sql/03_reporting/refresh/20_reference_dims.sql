-- refresh/20_reference_dims.sql: reference dimensions. Add new rows, correct names, never delete.

INSERT INTO dw.dim_specialty (specialty_id, specialty_name)
SELECT specialty_id, coalesce(nullif(btrim(specialty_name), ''), 'Unnamed specialty ' || specialty_id)
FROM etl.stg_specialties
ON CONFLICT (specialty_id) DO UPDATE SET specialty_name = EXCLUDED.specialty_name
WHERE dw.dim_specialty.specialty_name IS DISTINCT FROM EXCLUDED.specialty_name;

INSERT INTO dw.dim_department (department_id, department_name, hospital_id, hospital_name)
SELECT department_id, coalesce(nullif(btrim(department_name), ''), 'Unnamed department ' || department_id),
       hospital_id, hospital_name
FROM etl.stg_departments
ON CONFLICT (department_id) DO UPDATE
   SET department_name = EXCLUDED.department_name, hospital_id = EXCLUDED.hospital_id, hospital_name = EXCLUDED.hospital_name
WHERE (dw.dim_department.department_name, dw.dim_department.hospital_id, dw.dim_department.hospital_name)
      IS DISTINCT FROM (EXCLUDED.department_name, EXCLUDED.hospital_id, EXCLUDED.hospital_name);

-- Diagnosis codes, cleaned (F-04). Description = the one most often written for that code.
INSERT INTO dw.dim_diagnosis (icd10_code, icd10_description)
SELECT etl.clean_icd10(icd10_code), mode() WITHIN GROUP (ORDER BY icd10_description)
FROM etl.stg_diagnoses
WHERE etl.clean_icd10(icd10_code) <> 'UNKNOWN'
GROUP BY 1
ON CONFLICT (icd10_code) DO UPDATE SET icd10_description = EXCLUDED.icd10_description
WHERE dw.dim_diagnosis.icd10_description IS DISTINCT FROM EXCLUDED.icd10_description;

INSERT INTO dw.dim_procedure (cpt_code, cpt_description)
SELECT etl.clean_cpt(cpt_code), mode() WITHIN GROUP (ORDER BY cpt_description)
FROM etl.stg_procedures
WHERE etl.clean_cpt(cpt_code) <> 'UNKNOWN'
GROUP BY 1
ON CONFLICT (cpt_code) DO UPDATE SET cpt_description = EXCLUDED.cpt_description
WHERE dw.dim_procedure.cpt_description IS DISTINCT FROM EXCLUDED.cpt_description;
ANALYZE dw.dim_specialty, dw.dim_department, dw.dim_diagnosis, dw.dim_procedure, dw.dim_date;
\echo '   reference dimensions up to date'
