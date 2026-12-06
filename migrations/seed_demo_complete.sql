-- SA Portal complete demonstration dataset.
-- Run with psql ON_ERROR_STOP enabled. Existing records are preserved.
-- Demo users use password Demo@123; the Super Admin password is unchanged.

\set ON_ERROR_STOP on
BEGIN;

CREATE TEMP TABLE demo_context ON COMMIT DROP AS
SELECT cw.id AS workspace_id,
       cw.home_org_id AS root_org_id,
       (SELECT id FROM organizations WHERE workspace_id=cw.id AND name='SA Sales' LIMIT 1) AS sales_org_id,
       (SELECT id FROM users WHERE workspace_id=cw.id AND role='super_admin' ORDER BY created_at LIMIT 1) AS admin_id
FROM client_workspaces cw
WHERE cw.code='SA';

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM demo_context) THEN
        RAISE EXCEPTION 'SA workspace is missing';
    END IF;
END $$;

-- Enable every installed business area for the demonstration workspace.
UPDATE client_workspaces
SET settings = settings || jsonb_build_object(
    'features', COALESCE(settings->'features','{}'::jsonb) ||
        '{"sales":true,"attendance":true,"leaves":true,"payroll":true,"claims":true,
          "timesheets":true,"field_tracking":true,"operations":true,"reports":true,
          "ai":true,"notifications":true}'::jsonb
), updated_at=now()
WHERE id=(SELECT workspace_id FROM demo_context);

-- Internal divisions and external customer companies.
INSERT INTO organizations(id,name,parent_id,workspace_id,kind,settings)
SELECT v.id::uuid,v.name,c.root_org_id,c.workspace_id,'internal',v.settings::jsonb
FROM demo_context c
CROSS JOIN (VALUES
    ('d1000000-0000-4000-8000-000000000101','SA Engineering','{"address":"Chennai, Tamil Nadu","latitude":13.0827,"longitude":80.2707}'),
    ('d1000000-0000-4000-8000-000000000102','SA Projects','{"address":"Chennai, Tamil Nadu","latitude":13.0827,"longitude":80.2707}'),
    ('d1000000-0000-4000-8000-000000000103','SA Service Operations','{"address":"Chennai, Tamil Nadu","latitude":13.0827,"longitude":80.2707}')
) AS v(id,name,settings)
WHERE NOT EXISTS (SELECT 1 FROM organizations o WHERE o.workspace_id=c.workspace_id AND o.kind='internal' AND lower(o.name)=lower(v.name))
ON CONFLICT (id) DO NOTHING;

INSERT INTO organizations(id,name,parent_id,workspace_id,kind,settings,custom_fields)
SELECT v.id::uuid,v.name,NULL,c.workspace_id,'customer',v.settings::jsonb,'{}'::jsonb
FROM demo_context c
CROSS JOIN (VALUES
    ('d1000000-0000-4000-8000-000000000201','Larsen & Toubro Industrial','{"address":"Manapakkam, Chennai, Tamil Nadu","latitude":13.0213,"longitude":80.1831}','{"industry":"Engineering & Manufacturing","contact_person":"Ravi Prakash"}'),
    ('d1000000-0000-4000-8000-000000000202','TVS Industrial Solutions','{"address":"Hosur, Tamil Nadu","latitude":12.7409,"longitude":77.8253}','{"industry":"Automotive","contact_person":"Meena Iyer"}'),
    ('d1000000-0000-4000-8000-000000000203','Kaveri Process Plants','{"address":"Ambattur Industrial Estate, Chennai","latitude":13.1143,"longitude":80.1481}','{"industry":"Process Engineering","contact_person":"Arvind Rao"}'),
    ('d1000000-0000-4000-8000-000000000204','Green Energy Estates','{"address":"Coimbatore, Tamil Nadu","latitude":11.0168,"longitude":76.9558}','{"industry":"Renewable Energy","contact_person":"Kavya Menon"}')
) AS v(id,name,settings,fields)
WHERE NOT EXISTS (SELECT 1 FROM organizations o WHERE o.workspace_id=c.workspace_id AND o.kind='customer' AND lower(o.name)=lower(v.name))
ON CONFLICT (id) DO NOTHING;

-- Legacy location records remain required by visits and beat-plan items.
INSERT INTO clients(id,org_id,name,contact_person,phone,email,address,lat,lng,industry,created_by)
SELECT v.id::uuid,c.root_org_id,v.name,v.contact,v.phone,v.email,v.address,v.lat,v.lng,v.industry,c.admin_id
FROM demo_context c
CROSS JOIN (VALUES
    ('d1000000-0000-4000-8000-000000000301','Larsen & Toubro Industrial','Ravi Prakash','9811100001','ravi.prakash@example.com','Manapakkam, Chennai',13.0213,80.1831,'Engineering & Manufacturing'),
    ('d1000000-0000-4000-8000-000000000302','TVS Industrial Solutions','Meena Iyer','9811100002','meena.iyer@example.com','Hosur, Tamil Nadu',12.7409,77.8253,'Automotive'),
    ('d1000000-0000-4000-8000-000000000303','Kaveri Process Plants','Arvind Rao','9811100003','arvind.rao@example.com','Ambattur, Chennai',13.1143,80.1481,'Process Engineering'),
    ('d1000000-0000-4000-8000-000000000304','Green Energy Estates','Kavya Menon','9811100004','kavya.menon@example.com','Coimbatore, Tamil Nadu',11.0168,76.9558,'Renewable Energy')
) AS v(id,name,contact,phone,email,address,lat,lng,industry)
WHERE NOT EXISTS (SELECT 1 FROM clients x WHERE lower(x.name)=lower(v.name) AND x.org_id=c.root_org_id)
ON CONFLICT (id) DO NOTHING;

-- A usable manager -> lead -> field-team hierarchy. Password: Demo@123.
INSERT INTO users(id,workspace_id,org_id,name,first_name,last_name,username,email,mobile,role,role_id,manager_id,employee_code,vehicle,home_lat,home_lng,password_hash)
SELECT v.id::uuid,c.workspace_id,v.org::uuid,v.name,v.first_name,v.last_name,v.username,v.email,v.mobile,v.role::user_role,
       (SELECT id FROM roles WHERE workspace_id=c.workspace_id AND base_role=v.role::user_role LIMIT 1),
       v.manager::uuid,v.code,v.vehicle::vehicle_type,v.lat,v.lng,
       crypt(encode(digest('Demo@123','sha256'),'hex'),gen_salt('bf'))
FROM demo_context c
CROSS JOIN (VALUES
    ('00000000-0000-0000-0000-000000000021',(SELECT root_org_id FROM demo_context),'Suresh Manager','Suresh','Manager','suresh','suresh@saportal.local','9000000001','manager',(SELECT admin_id FROM demo_context),'100',NULL,13.0827,80.2707),
    ('00000000-0000-0000-0000-000000000022',(SELECT sales_org_id FROM demo_context),'Latha Lead','Latha','Lead','latha','latha@saportal.local','9000000002','lead','00000000-0000-0000-0000-000000000021','111',NULL,13.0827,80.2707),
    ('00000000-0000-0000-0000-000000000023',(SELECT sales_org_id FROM demo_context),'Karthik Lead','Karthik','Lead','karthik','karthik@saportal.local','9000000003','lead','00000000-0000-0000-0000-000000000021','110',NULL,13.0827,80.2707),
    ('00000000-0000-0000-0000-000000000024',(SELECT sales_org_id FROM demo_context),'Anitha Rao','Anitha','Rao','anitha','anitha@saportal.local','9000000004','marketing_user','00000000-0000-0000-0000-000000000022','131','two_wheeler',13.0068,80.2206),
    ('00000000-0000-0000-0000-000000000025',(SELECT sales_org_id FROM demo_context),'Bala Kumar','Bala','Kumar','bala','bala@saportal.local','9000000005','marketing_user','00000000-0000-0000-0000-000000000022','132','car',13.0827,80.2707),
    ('00000000-0000-0000-0000-000000000026','d1000000-0000-4000-8000-000000000102','Chandru Vel','Chandru','Vel','chandru','chandru@saportal.local','9000000006','marketing_user','00000000-0000-0000-0000-000000000023','133','two_wheeler',11.0168,76.9558),
    ('00000000-0000-0000-0000-000000000027',(SELECT sales_org_id FROM demo_context),'Divya Sri','Divya','Sri','divya','divya@saportal.local','9000000007','marketing_user','00000000-0000-0000-0000-000000000023','134','car',13.0068,80.2206)
) AS v(id,org,name,first_name,last_name,username,email,mobile,role,manager,code,vehicle,lat,lng)
WHERE NOT EXISTS (SELECT 1 FROM users u WHERE lower(u.email::text)=lower(v.email))
ON CONFLICT (id) DO NOTHING;

INSERT INTO expense_rates(org_id,vehicle,rate_per_km,km_cap_daily,effective_from)
SELECT o.id,v.vehicle::vehicle_type,v.rate,200,'2026-01-01'
FROM organizations o
CROSS JOIN (VALUES ('two_wheeler',3.50),('car',8.00)) AS v(vehicle,rate)
WHERE o.workspace_id=(SELECT workspace_id FROM demo_context) AND o.kind='internal'
ON CONFLICT (org_id,vehicle,effective_from) DO NOTHING;

-- Product hierarchy: segment -> vertical -> brand -> sellable item.
INSERT INTO product_master(id,org_id,parent_id,level,name,head_user_id,sort_order)
SELECT v.id::uuid,c.root_org_id,NULL,1,v.name,(SELECT admin_id FROM demo_context),v.sort
FROM demo_context c CROSS JOIN (VALUES
    ('d1000000-0000-4000-8000-000000001001','Industrial Automation',1),
    ('d1000000-0000-4000-8000-000000001002','Renewable Energy',2)
) AS v(id,name,sort)
ON CONFLICT (id) DO NOTHING;

INSERT INTO product_master(id,org_id,parent_id,level,name,head_user_id,sort_order)
SELECT v.id::uuid,c.root_org_id,v.parent::uuid,2,v.name,'00000000-0000-0000-0000-000000000021',v.sort
FROM demo_context c CROSS JOIN (VALUES
    ('d1000000-0000-4000-8000-000000001101','d1000000-0000-4000-8000-000000001001','Instrumentation',1),
    ('d1000000-0000-4000-8000-000000001102','d1000000-0000-4000-8000-000000001001','Drives & Controls',2),
    ('d1000000-0000-4000-8000-000000001103','d1000000-0000-4000-8000-000000001002','Rooftop Solar',1)
) AS v(id,parent,name,sort)
ON CONFLICT (id) DO NOTHING;

INSERT INTO product_master(id,org_id,parent_id,level,name,head_user_id,sort_order)
SELECT v.id::uuid,c.root_org_id,v.parent::uuid,3,v.name,'00000000-0000-0000-0000-000000000022',v.sort
FROM demo_context c CROSS JOIN (VALUES
    ('d1000000-0000-4000-8000-000000001201','d1000000-0000-4000-8000-000000001101','SA Controls',1),
    ('d1000000-0000-4000-8000-000000001202','d1000000-0000-4000-8000-000000001102','Danfoss',1),
    ('d1000000-0000-4000-8000-000000001203','d1000000-0000-4000-8000-000000001103','SA Solar',1)
) AS v(id,parent,name,sort)
ON CONFLICT (id) DO NOTHING;

INSERT INTO product_master(id,org_id,parent_id,level,name,item_code,unit_price,price_deviation,sort_order,attributes)
SELECT v.id::uuid,c.root_org_id,v.parent::uuid,4,v.name,v.code,v.price,v.deviation,v.sort,v.attributes::jsonb
FROM demo_context c CROSS JOIN (VALUES
    ('d1000000-0000-4000-8000-000000002001','d1000000-0000-4000-8000-000000001201','Pressure Transmitter PT-100','SA-PT-100',18500,5,1,'{"unit":"Nos","warranty":"12 months"}'),
    ('d1000000-0000-4000-8000-000000002002','d1000000-0000-4000-8000-000000001202','VFD Drive FC-302 7.5kW','DAN-FC302-7',52000,4,1,'{"unit":"Nos","power":"7.5 kW"}'),
    ('d1000000-0000-4000-8000-000000002003','d1000000-0000-4000-8000-000000001201','Control Valve DN50 PN16','SA-CV-DN50',46500,5,2,'{"unit":"Nos","material":"SS316"}'),
    ('d1000000-0000-4000-8000-000000002004','d1000000-0000-4000-8000-000000001202','PLC Control Panel CP-1000','SA-CP-1000',380000,3,2,'{"unit":"Set","warranty":"24 months"}'),
    ('d1000000-0000-4000-8000-000000002005','d1000000-0000-4000-8000-000000001203','Monocrystalline Solar Panel 550W','SA-SP-550',24000,4,1,'{"unit":"Nos","capacity":"550 Wp"}'),
    ('d1000000-0000-4000-8000-000000002006','d1000000-0000-4000-8000-000000001203','Solar Inverter 10kW','SA-SI-10K',85000,4,2,'{"unit":"Nos","capacity":"10 kW"}'),
    ('d1000000-0000-4000-8000-000000002007','d1000000-0000-4000-8000-000000001201','Water Softener WS-500','SA-WS-500',68000,4,3,'{"unit":"Set","flow":"500 LPH"}'),
    ('d1000000-0000-4000-8000-000000002008','d1000000-0000-4000-8000-000000001201','RO Plant 1000 LPH','SA-RO-1000',420000,3,4,'{"unit":"Set","flow":"1000 LPH"}')
) AS v(id,parent,name,code,price,deviation,sort,attributes)
ON CONFLICT (id) DO NOTHING;

INSERT INTO user_product_nodes(user_id,node_id,org_id)
SELECT u.id,p.id,u.org_id FROM users u JOIN product_master p ON p.id IN
    ('d1000000-0000-4000-8000-000000001001','d1000000-0000-4000-8000-000000001101','d1000000-0000-4000-8000-000000001102')
WHERE u.email IN ('anitha@saportal.local','bala@saportal.local','karthik@saportal.local')
ON CONFLICT DO NOTHING;
INSERT INTO user_product_nodes(user_id,node_id,org_id)
SELECT u.id,p.id,u.org_id FROM users u JOIN product_master p ON p.id IN
    ('d1000000-0000-4000-8000-000000001002','d1000000-0000-4000-8000-000000001103')
WHERE u.email IN ('chandru@saportal.local','divya@saportal.local','latha@saportal.local')
ON CONFLICT DO NOTHING;

-- Ten linked opportunities covering open, won, lost and approval states.
INSERT INTO projects(id,org_id,client_id,customer_org_id,name,description,target_value,tentative_close_date,stage_id,lead_source_user_id,salesperson_id,created_by,created_at,closed_amount,closed_at,status,opportunity_number,segment_id,vertical_id,approval_status,approval_level,approver_id,approved_at,approval_note)
SELECT v.id::uuid,c.sales_org_id,v.client::uuid,v.customer::uuid,v.name,v.description,v.target::numeric,
       CURRENT_DATE+v.close_in::int,
       (SELECT id FROM stage_master WHERE workspace_id=c.workspace_id AND name=v.stage),
       v.owner::uuid,v.owner::uuid,v.owner::uuid,now()-(v.age||' days')::interval,
       v.closed::numeric,CASE WHEN v.closed IS NOT NULL OR v.stage='Rejected' THEN now()-(v.age||' days')::interval+interval '10 days' END,
       CASE WHEN v.stage='Closed' THEN 'completed'::project_status ELSE 'active'::project_status END,
       v.number,v.segment::uuid,v.vertical::uuid,v.approval,
       CASE WHEN v.approval='pending' THEN 'business_head' WHEN v.approval='approved' THEN 'vertical_head' END,
       CASE WHEN v.approval='approved' THEN '00000000-0000-0000-0000-000000000021'::uuid END,
       CASE WHEN v.approval='approved' THEN now()-(v.age||' days')::interval+interval '1 day' END,
       CASE WHEN v.approval='approved' THEN 'Commercials and scope reviewed.' WHEN v.approval='pending' THEN 'Management approval requested for quoted value.' END
FROM demo_context c CROSS JOIN (VALUES
    ('d1000000-0000-4000-8000-000000003001','d1000000-0000-4000-8000-000000000301','d1000000-0000-4000-8000-000000000201','L&T Rooftop Solar Phase 1','Supply and commissioning of rooftop solar modules.','240000','15','Closed','00000000-0000-0000-0000-000000000024','120','240000','DEMO-OPP-2026-001','d1000000-0000-4000-8000-000000001002','d1000000-0000-4000-8000-000000001103','approved'),
    ('d1000000-0000-4000-8000-000000003002','d1000000-0000-4000-8000-000000000302','d1000000-0000-4000-8000-000000000202','TVS Drive Modernization','Replace legacy drives across the assembly line.','208000','25','Negotiation','00000000-0000-0000-0000-000000000025','80',NULL,'DEMO-OPP-2026-002','d1000000-0000-4000-8000-000000001001','d1000000-0000-4000-8000-000000001102','approved'),
    ('d1000000-0000-4000-8000-000000003003','d1000000-0000-4000-8000-000000000303','d1000000-0000-4000-8000-000000000203','Kaveri Water Treatment Expansion','Two RO plants for the new production block.','840000','35','Proposal Sent','00000000-0000-0000-0000-000000000026','45',NULL,'DEMO-OPP-2026-003','d1000000-0000-4000-8000-000000001001','d1000000-0000-4000-8000-000000001101','pending'),
    ('d1000000-0000-4000-8000-000000003004','d1000000-0000-4000-8000-000000000301','d1000000-0000-4000-8000-000000000201','L&T Automation Panel Package','PLC panels for three production cells.','1140000','45','Qualified','00000000-0000-0000-0000-000000000025','25',NULL,'DEMO-OPP-2026-004','d1000000-0000-4000-8000-000000001001','d1000000-0000-4000-8000-000000001102','pending'),
    ('d1000000-0000-4000-8000-000000003005','d1000000-0000-4000-8000-000000000303','d1000000-0000-4000-8000-000000000203','Kaveri Control Valve Contract','Annual control-valve supply agreement.','465000','20','Negotiation','00000000-0000-0000-0000-000000000024','35',NULL,'DEMO-OPP-2026-005','d1000000-0000-4000-8000-000000001001','d1000000-0000-4000-8000-000000001101','approved'),
    ('d1000000-0000-4000-8000-000000003006','d1000000-0000-4000-8000-000000000302','d1000000-0000-4000-8000-000000000202','TVS Instrumentation Retrofit','Pressure transmitters for line modernization.','370000','30','Proposal Sent','00000000-0000-0000-0000-000000000025','20',NULL,'DEMO-OPP-2026-006','d1000000-0000-4000-8000-000000001001','d1000000-0000-4000-8000-000000001101','approved'),
    ('d1000000-0000-4000-8000-000000003007','d1000000-0000-4000-8000-000000000304','d1000000-0000-4000-8000-000000000204','Green Energy Water Softening','Water softeners for five residential blocks.','340000','60','Client Visit','00000000-0000-0000-0000-000000000027','12',NULL,'DEMO-OPP-2026-007','d1000000-0000-4000-8000-000000001002','d1000000-0000-4000-8000-000000001103','pending'),
    ('d1000000-0000-4000-8000-000000003008','d1000000-0000-4000-8000-000000000304','d1000000-0000-4000-8000-000000000204','Green Energy Inverter Upgrade','Inverter upgrade for two rooftop plants.','170000','18','Closed','00000000-0000-0000-0000-000000000027','55','170000','DEMO-OPP-2026-008','d1000000-0000-4000-8000-000000001002','d1000000-0000-4000-8000-000000001103','approved'),
    ('d1000000-0000-4000-8000-000000003009','d1000000-0000-4000-8000-000000000302','d1000000-0000-4000-8000-000000000202','TVS Paint Shop Drives','Drive package for the paint-shop expansion.','312000','70','Created','00000000-0000-0000-0000-000000000025','5',NULL,'DEMO-OPP-2026-009','d1000000-0000-4000-8000-000000001001','d1000000-0000-4000-8000-000000001102','approved'),
    ('d1000000-0000-4000-8000-000000003010','d1000000-0000-4000-8000-000000000303','d1000000-0000-4000-8000-000000000203','Kaveri Pilot RO System','Pilot system postponed after technical evaluation.','420000','0','Rejected','00000000-0000-0000-0000-000000000026','90',NULL,'DEMO-OPP-2026-010','d1000000-0000-4000-8000-000000001001','d1000000-0000-4000-8000-000000001101','rejected')
) AS v(id,client,customer,name,description,target,close_in,stage,owner,age,closed,number,segment,vertical,approval)
ON CONFLICT (id) DO NOTHING;

INSERT INTO project_members(project_id,user_id,org_id,role)
SELECT p.id,u.id,p.org_id,u.role FROM projects p JOIN users u ON u.id=p.salesperson_id
WHERE p.id BETWEEN 'd1000000-0000-4000-8000-000000003001' AND 'd1000000-0000-4000-8000-000000003010'
ON CONFLICT DO NOTHING;
INSERT INTO project_members(project_id,user_id,org_id,role)
SELECT p.id,u.manager_id,p.org_id,'lead' FROM projects p JOIN users u ON u.id=p.salesperson_id
WHERE p.id BETWEEN 'd1000000-0000-4000-8000-000000003001' AND 'd1000000-0000-4000-8000-000000003010' AND u.manager_id IS NOT NULL
ON CONFLICT DO NOTHING;

INSERT INTO opportunity_items(id,org_id,project_id,item_id,qty,unit_price)
SELECT v.id::uuid,p.org_id,p.id,pm.id,v.qty,pm.unit_price
FROM (VALUES
    ('d1000000-0000-4000-8000-000000003101','d1000000-0000-4000-8000-000000003001','d1000000-0000-4000-8000-000000002005',10),
    ('d1000000-0000-4000-8000-000000003102','d1000000-0000-4000-8000-000000003002','d1000000-0000-4000-8000-000000002002',4),
    ('d1000000-0000-4000-8000-000000003103','d1000000-0000-4000-8000-000000003003','d1000000-0000-4000-8000-000000002008',2),
    ('d1000000-0000-4000-8000-000000003104','d1000000-0000-4000-8000-000000003004','d1000000-0000-4000-8000-000000002004',3),
    ('d1000000-0000-4000-8000-000000003105','d1000000-0000-4000-8000-000000003005','d1000000-0000-4000-8000-000000002003',10),
    ('d1000000-0000-4000-8000-000000003106','d1000000-0000-4000-8000-000000003006','d1000000-0000-4000-8000-000000002001',20),
    ('d1000000-0000-4000-8000-000000003107','d1000000-0000-4000-8000-000000003007','d1000000-0000-4000-8000-000000002007',5),
    ('d1000000-0000-4000-8000-000000003108','d1000000-0000-4000-8000-000000003008','d1000000-0000-4000-8000-000000002006',2),
    ('d1000000-0000-4000-8000-000000003109','d1000000-0000-4000-8000-000000003009','d1000000-0000-4000-8000-000000002002',6),
    ('d1000000-0000-4000-8000-000000003110','d1000000-0000-4000-8000-000000003010','d1000000-0000-4000-8000-000000002008',1)
) AS v(id,project,item,qty)
JOIN projects p ON p.id=v.project::uuid JOIN product_master pm ON pm.id=v.item::uuid
ON CONFLICT (project_id,item_id) DO NOTHING;

INSERT INTO opportunity_contacts(id,org_id,project_id,name,email,mobile,role,dept,created_by)
SELECT v.id::uuid,p.org_id,p.id,v.name,v.email,v.mobile,v.role,v.dept,p.salesperson_id
FROM (VALUES
    ('d1000000-0000-4000-8000-000000004001','d1000000-0000-4000-8000-000000003001','Ravi Prakash','ravi.prakash@example.com','9811100001','Decision Maker','Purchase'),
    ('d1000000-0000-4000-8000-000000004002','d1000000-0000-4000-8000-000000003002','Meena Iyer','meena.iyer@example.com','9811100002','Project Sponsor','Engineering'),
    ('d1000000-0000-4000-8000-000000004003','d1000000-0000-4000-8000-000000003003','Arvind Rao','arvind.rao@example.com','9811100003','Technical Evaluator','Utilities'),
    ('d1000000-0000-4000-8000-000000004004','d1000000-0000-4000-8000-000000003007','Kavya Menon','kavya.menon@example.com','9811100004','Commercial Approver','Finance')
) AS v(id,project,name,email,mobile,role,dept) JOIN projects p ON p.id=v.project::uuid
ON CONFLICT (id) DO NOTHING;

INSERT INTO opportunity_remarks(id,org_id,project_id,user_id,body,created_at)
SELECT v.id::uuid,p.org_id,p.id,p.salesperson_id,v.body,now()-v.age*interval '1 day'
FROM (VALUES
    ('d1000000-0000-4000-8000-000000004101','d1000000-0000-4000-8000-000000003002','Customer approved the technical scope; commercial revision is in progress.',2),
    ('d1000000-0000-4000-8000-000000004102','d1000000-0000-4000-8000-000000003003','Site layout and inlet-water analysis received from the utilities team.',1),
    ('d1000000-0000-4000-8000-000000004103','d1000000-0000-4000-8000-000000003005','Purchase team requested delivery in two lots.',1),
    ('d1000000-0000-4000-8000-000000004104','d1000000-0000-4000-8000-000000003007','Decision meeting scheduled with the facilities head.',3)
) AS v(id,project,body,age) JOIN projects p ON p.id=v.project::uuid
ON CONFLICT (id) DO NOTHING;

INSERT INTO stage_change_requests(id,org_id,project_id,requested_by,from_stage_id,to_stage_id,remark,closed_amount,status)
SELECT 'd1000000-0000-4000-8000-000000004201',p.org_id,p.id,p.salesperson_id,p.stage_id,
       (SELECT id FROM stage_master WHERE workspace_id=c.workspace_id AND name='Closed'),
       'Customer PO received; request final closure.',240000,'pending'
FROM projects p CROSS JOIN demo_context c
WHERE p.id='d1000000-0000-4000-8000-000000003005'
ON CONFLICT (id) DO NOTHING;

INSERT INTO targets(id,org_id,user_id,title,period_start,period_end,target_amount,created_by)
SELECT v.id::uuid,c.sales_org_id,v.owner::uuid,'FY Q3 sales target',date_trunc('quarter',CURRENT_DATE)::date,
       (date_trunc('quarter',CURRENT_DATE)+interval '3 months - 1 day')::date,v.amount,c.admin_id
FROM demo_context c CROSS JOIN (VALUES
    ('d1000000-0000-4000-8000-000000004301','00000000-0000-0000-0000-000000000024',1000000),
    ('d1000000-0000-4000-8000-000000004302','00000000-0000-0000-0000-000000000025',1500000),
    ('d1000000-0000-4000-8000-000000004303','00000000-0000-0000-0000-000000000026',1200000),
    ('d1000000-0000-4000-8000-000000004304','00000000-0000-0000-0000-000000000027',900000)
) AS v(id,owner,amount)
ON CONFLICT (id) DO NOTHING;

INSERT INTO closures(org_id,user_id,target_id,client_id,project_id,title,value,closed_on,remarks)
SELECT p.org_id,p.salesperson_id,t.id,p.client_id,p.id,p.name,p.closed_amount,p.closed_at::date,'Demonstration won order.'
FROM projects p LEFT JOIN targets t ON t.user_id=p.salesperson_id
WHERE p.id IN ('d1000000-0000-4000-8000-000000003001','d1000000-0000-4000-8000-000000003008')
  AND NOT EXISTS (SELECT 1 FROM closures existing WHERE existing.project_id=p.id)
ON CONFLICT DO NOTHING;

-- Attendance for the last fourteen calendar days, excluding weekends.
INSERT INTO daily_logs(id,org_id,user_id,day,work_mode,approval,lead_by,lead_at,hr_by,hr_at,approval_remarks,
                       check_in_at,check_in_lat,check_in_lng,check_in_type,check_out_at,check_out_lat,check_out_lng,check_out_type,
                       total_km,work_description,shift_key,scheduled_start_at,scheduled_end_at,late_minutes,gross_hours,net_hours,attendance_status,policy_snapshot)
SELECT gen_random_uuid(),u.org_id,u.id,CURRENT_DATE-v.doff,m.mode,
       CASE WHEN m.mode='office' THEN 'none'::attendance_approval WHEN v.doff=0 THEN 'pending_lead'::attendance_approval ELSE 'approved'::attendance_approval END,
       CASE WHEN m.mode<>'office' AND v.doff>0 THEN u.manager_id END,
       CASE WHEN m.mode<>'office' AND v.doff>0 THEN ((CURRENT_DATE-v.doff)+time '10:00') AT TIME ZONE 'Asia/Kolkata' END,
       CASE WHEN m.mode<>'office' AND v.doff>0 THEN c.admin_id END,
       CASE WHEN m.mode<>'office' AND v.doff>0 THEN ((CURRENT_DATE-v.doff)+time '11:00') AT TIME ZONE 'Asia/Kolkata' END,
       CASE WHEN m.mode<>'office' AND v.doff>0 THEN 'Approved for the assigned business activity.' END,
       ((CURRENT_DATE-v.doff)+time '09:15') AT TIME ZONE 'Asia/Kolkata',13.0827,80.2707,
       CASE WHEN m.mode='office' THEN 'office'::check_point_type ELSE 'other'::check_point_type END,
       CASE WHEN v.doff>0 THEN ((CURRENT_DATE-v.doff)+time '18:00') AT TIME ZONE 'Asia/Kolkata' END,
       13.0827,80.2707,CASE WHEN v.doff>0 THEN CASE WHEN m.mode='office' THEN 'office'::check_point_type ELSE 'other'::check_point_type END END,
       CASE WHEN m.mode IN ('site_visit','od') THEN 18.5 ELSE 0 END,
       CASE m.mode WHEN 'office' THEN 'Office work, customer coordination and reporting.' WHEN 'wfh' THEN 'Remote quotation preparation and CRM updates.' WHEN 'site_visit' THEN 'Customer site visit and technical requirement collection.' ELSE 'Official duty at customer location.' END,
       'general',((CURRENT_DATE-v.doff)+time '09:00') AT TIME ZONE 'Asia/Kolkata',((CURRENT_DATE-v.doff)+time '18:00') AT TIME ZONE 'Asia/Kolkata',
       15,CASE WHEN v.doff>0 THEN 8.75 END,CASE WHEN v.doff>0 THEN 8.0 END,
       CASE WHEN v.doff=0 THEN 'open' ELSE 'present' END,'{"source":"demo","general_shift":"09:00-18:00"}'::jsonb
FROM demo_context c
JOIN users u ON u.email IN ('anitha@saportal.local','bala@saportal.local','chandru@saportal.local','divya@saportal.local')
CROSS JOIN generate_series(0,13) AS v(doff)
CROSS JOIN LATERAL (SELECT CASE WHEN v.doff%7=2 THEN 'wfh'::work_mode WHEN v.doff%7=4 THEN 'site_visit'::work_mode WHEN v.doff%7=6 THEN 'od'::work_mode ELSE 'office'::work_mode END AS mode) m
WHERE EXTRACT(isodow FROM CURRENT_DATE-v.doff)<6
ON CONFLICT (user_id,day) DO NOTHING;

INSERT INTO regularizations(id,org_id,user_id,day,check_in_at,check_out_at,work_mode,reason,status,lead_by,lead_at,remarks)
SELECT v.id::uuid,u.org_id,u.id,CURRENT_DATE-3,((CURRENT_DATE-3)+time '09:10') AT TIME ZONE 'Asia/Kolkata',
       ((CURRENT_DATE-3)+time '18:05') AT TIME ZONE 'Asia/Kolkata','office',v.reason,v.status::leave_status,
       u.manager_id,CASE WHEN v.status<>'pending_lead' THEN now()-interval '1 day' END,v.remarks
FROM (VALUES
    ('d1000000-0000-4000-8000-000000005001','00000000-0000-0000-0000-000000000024','Mobile location permission was unavailable during check-out.','pending_lead','Awaiting lead review.'),
    ('d1000000-0000-4000-8000-000000005002','00000000-0000-0000-0000-000000000025','Forgot to record check-out after a customer meeting.','approved','Corrected against the approved visit record.')
) AS v(id,email,reason,status,remarks) JOIN users u ON u.id=v.email::uuid
ON CONFLICT (user_id,day) DO NOTHING;

-- Field visits, comments and GPS trails.
INSERT INTO visits(id,org_id,daily_log_id,user_id,project_id,client_id,mode,purpose,outcome,next_plan,next_plan_date,km,status,arrived_at,completed_at,approved_by,approved_at,approval_remarks)
SELECT v.id::uuid,u.org_id,dl.id,u.id,v.project::uuid,v.client::uuid,'direct',v.purpose,v.outcome,v.next_plan,CURRENT_DATE+7,v.km,v.status::visit_status,
       (dl.day+time '11:00') AT TIME ZONE 'Asia/Kolkata',(dl.day+time '12:30') AT TIME ZONE 'Asia/Kolkata',
       CASE WHEN v.status='approved' THEN u.manager_id END,
       CASE WHEN v.status='approved' THEN (dl.day+time '15:00') AT TIME ZONE 'Asia/Kolkata' END,
       CASE WHEN v.status='approved' THEN 'Visit and distance verified.' WHEN v.status='pending_approval' THEN 'Awaiting manager approval.' END
FROM (VALUES
    ('d1000000-0000-4000-8000-000000005101','00000000-0000-0000-0000-000000000024','d1000000-0000-4000-8000-000000003005','d1000000-0000-4000-8000-000000000303',1,'Control-valve technical and commercial review','Customer accepted the revised delivery schedule.','Submit final commercial quotation.',18.0,'approved'),
    ('d1000000-0000-4000-8000-000000005102','00000000-0000-0000-0000-000000000025','d1000000-0000-4000-8000-000000003002','d1000000-0000-4000-8000-000000000302',2,'Drive-panel inspection and compatibility check','Collected motor ratings and panel photographs.','Share revised bill of quantities.',32.0,'pending_approval'),
    ('d1000000-0000-4000-8000-000000005103','00000000-0000-0000-0000-000000000026','d1000000-0000-4000-8000-000000003003','d1000000-0000-4000-8000-000000000303',1,'Water-treatment site survey','Measured inlet pressure and available installation area.','Issue technical proposal.',26.5,'approved'),
    ('d1000000-0000-4000-8000-000000005104','00000000-0000-0000-0000-000000000027','d1000000-0000-4000-8000-000000003007','d1000000-0000-4000-8000-000000000304',2,'Rooftop and water-system assessment','Confirmed installation location with facilities team.','Arrange engineering review.',19.0,'approved'),
    ('d1000000-0000-4000-8000-000000005105','00000000-0000-0000-0000-000000000024','d1000000-0000-4000-8000-000000003001','d1000000-0000-4000-8000-000000000301',3,'Solar handover and customer feedback','Handover documents accepted.','Schedule preventive maintenance.',14.5,'completed'),
    ('d1000000-0000-4000-8000-000000005106','00000000-0000-0000-0000-000000000025','d1000000-0000-4000-8000-000000003006','d1000000-0000-4000-8000-000000000302',4,'Instrumentation requirement meeting','Technical team shortlisted PT-100 transmitters.','Submit compliance statement.',21.0,'rejected')
) AS v(id,uid,project,client,log_offset,purpose,outcome,next_plan,km,status)
JOIN users u ON u.id=v.uid::uuid
JOIN LATERAL (SELECT id,day FROM daily_logs WHERE user_id=u.id ORDER BY day DESC OFFSET v.log_offset LIMIT 1) dl ON true
ON CONFLICT (id) DO NOTHING;

INSERT INTO visit_comments(id,org_id,visit_id,user_id,body,mentioned)
SELECT v.id::uuid,vis.org_id,vis.id,vis.user_id,v.body,ARRAY[vis.approved_by]::uuid[]
FROM (VALUES
    ('d1000000-0000-4000-8000-000000005201','d1000000-0000-4000-8000-000000005101','Customer requested the revised quotation by tomorrow afternoon.'),
    ('d1000000-0000-4000-8000-000000005202','d1000000-0000-4000-8000-000000005103','Engineering drawings have been attached to the opportunity workspace.')
) AS v(id,visit,body) JOIN visits vis ON vis.id=v.visit::uuid
ON CONFLICT (id) DO NOTHING;

INSERT INTO visit_gps_pings(org_id,visit_id,lat,lng,accuracy_m,pinged_at)
SELECT vis.org_id,vis.id,12.9+(v.seq*0.01),80.1+(v.seq*0.01),12.0,vis.arrived_at-(6-v.seq)*interval '10 minutes'
FROM visits vis CROSS JOIN generate_series(1,5) v(seq)
WHERE vis.id IN ('d1000000-0000-4000-8000-000000005101','d1000000-0000-4000-8000-000000005103','d1000000-0000-4000-8000-000000005104')
  AND NOT EXISTS (SELECT 1 FROM visit_gps_pings gp WHERE gp.visit_id=vis.id);

-- Beat plans for current and next week.
INSERT INTO beat_plans(id,org_id,user_id,week_start,status,approved_by,approved_at,remarks)
SELECT v.id::uuid,u.org_id,u.id,date_trunc('week',CURRENT_DATE)::date+v.weeks*7,v.status::beat_plan_status,
       CASE WHEN v.status='approved' THEN u.manager_id END,CASE WHEN v.status='approved' THEN now()-interval '1 day' END,v.remarks
FROM (VALUES
    ('d1000000-0000-4000-8000-000000006001','00000000-0000-0000-0000-000000000024',0,'approved','Approved customer coverage plan.'),
    ('d1000000-0000-4000-8000-000000006002','00000000-0000-0000-0000-000000000025',0,'submitted','Submitted for manager review.'),
    ('d1000000-0000-4000-8000-000000006003','00000000-0000-0000-0000-000000000026',1,'draft','Next-week draft coverage plan.'),
    ('d1000000-0000-4000-8000-000000006004','00000000-0000-0000-0000-000000000027',1,'submitted','Next-week plan awaiting approval.')
) AS v(id,uid,weeks,status,remarks) JOIN users u ON u.id=v.uid::uuid
ON CONFLICT (user_id,week_start) DO NOTHING;

INSERT INTO beat_plan_items(id,org_id,plan_id,client_id,day,note,seq)
SELECT v.id::uuid,b.org_id,b.id,v.client::uuid,b.week_start+v.day,v.note,v.seq
FROM (VALUES
    ('d1000000-0000-4000-8000-000000006101','d1000000-0000-4000-8000-000000006001','d1000000-0000-4000-8000-000000000301',1,'Solar handover follow-up',1),
    ('d1000000-0000-4000-8000-000000006102','d1000000-0000-4000-8000-000000006001','d1000000-0000-4000-8000-000000000303',3,'Valve-contract negotiation',2),
    ('d1000000-0000-4000-8000-000000006103','d1000000-0000-4000-8000-000000006002','d1000000-0000-4000-8000-000000000302',2,'Drive compatibility review',1),
    ('d1000000-0000-4000-8000-000000006104','d1000000-0000-4000-8000-000000006003','d1000000-0000-4000-8000-000000000303',1,'RO-plant proposal discussion',1),
    ('d1000000-0000-4000-8000-000000006105','d1000000-0000-4000-8000-000000006004','d1000000-0000-4000-8000-000000000304',2,'Green Energy site review',1)
) AS v(id,plan,client,day,note,seq) JOIN beat_plans b ON b.id=v.plan::uuid
ON CONFLICT (id) DO NOTHING;

-- Outstation travel and local/outstation expenses.
INSERT INTO travel_trips(id,org_id,user_id,title,destination,start_date,end_date,status,submitted_at,approved_by,approved_at,approval_remarks)
SELECT v.id::uuid,u.org_id,u.id,v.title,v.destination,CURRENT_DATE+v.start_offset,CURRENT_DATE+v.end_offset,v.status::trip_status,
       CASE WHEN v.status<>'draft' THEN now()-interval '2 days' END,
       CASE WHEN v.status='approved' THEN u.manager_id END,CASE WHEN v.status='approved' THEN now()-interval '1 day' END,
       CASE WHEN v.status='approved' THEN 'Travel and bills approved.' END
FROM (VALUES
    ('d1000000-0000-4000-8000-000000005301','00000000-0000-0000-0000-000000000026','Coimbatore customer technical meet','Coimbatore',-8,-6,'approved'),
    ('d1000000-0000-4000-8000-000000005302','00000000-0000-0000-0000-000000000025','Hosur plant modernization survey','Hosur',-4,-3,'submitted'),
    ('d1000000-0000-4000-8000-000000005303','00000000-0000-0000-0000-000000000024','Chennai annual review meeting','Chennai',10,10,'draft')
) AS v(id,uid,title,destination,start_offset,end_offset,status) JOIN users u ON u.id=v.uid::uuid
ON CONFLICT (id) DO NOTHING;

INSERT INTO expenses(id,org_id,visit_id,trip_id,user_id,type,amount,km,rate_snapshot,receipt_key,note,spent_on)
SELECT v.id::uuid,u.org_id,v.visit::uuid,v.trip::uuid,u.id,v.type::expense_type,v.amount,v.km,v.rate,
       CASE WHEN v.trip IS NOT NULL THEN 'demo/receipts/'||v.id||'.pdf' END,v.note,CURRENT_DATE-v.age
FROM (VALUES
    ('d1000000-0000-4000-8000-000000005401','00000000-0000-0000-0000-000000000024','d1000000-0000-4000-8000-000000005101',NULL,'travel',144,18,8,'Car travel for control-valve review',2),
    ('d1000000-0000-4000-8000-000000005402','00000000-0000-0000-0000-000000000025','d1000000-0000-4000-8000-000000005102',NULL,'travel',112,32,3.5,'Bike travel for drive inspection',2),
    ('d1000000-0000-4000-8000-000000005403','00000000-0000-0000-0000-000000000027','d1000000-0000-4000-8000-000000005104',NULL,'travel',152,19,8,'Car travel for Green Energy assessment',2),
    ('d1000000-0000-4000-8000-000000005411','00000000-0000-0000-0000-000000000026',NULL,'d1000000-0000-4000-8000-000000005301','train',1450,NULL,NULL,'Chennai to Coimbatore train fare',8),
    ('d1000000-0000-4000-8000-000000005412','00000000-0000-0000-0000-000000000026',NULL,'d1000000-0000-4000-8000-000000005301','hotel',2800,NULL,NULL,'Two-night business hotel stay',7),
    ('d1000000-0000-4000-8000-000000005413','00000000-0000-0000-0000-000000000026',NULL,'d1000000-0000-4000-8000-000000005301','food',650,NULL,NULL,'Meals during approved travel',6),
    ('d1000000-0000-4000-8000-000000005414','00000000-0000-0000-0000-000000000025',NULL,'d1000000-0000-4000-8000-000000005302','bus',850,NULL,NULL,'Chennai to Hosur bus fare',4),
    ('d1000000-0000-4000-8000-000000005415','00000000-0000-0000-0000-000000000025',NULL,'d1000000-0000-4000-8000-000000005302','hotel',1800,NULL,NULL,'Hotel bill for plant survey',3)
) AS v(id,uid,visit,trip,type,amount,km,rate,note,age) JOIN users u ON u.id=v.uid::uuid
ON CONFLICT (id) DO NOTHING;

INSERT INTO claims(id,org_id,user_id,period_start,period_end,total_km,total_amount,status,tier1_by,tier1_at,tier2_by,tier2_at,claim_number,payment_status,paid_by,paid_at)
SELECT v.id::uuid,u.org_id,u.id,CURRENT_DATE-14,CURRENT_DATE,v.km,v.amount,v.status::claim_status,
       CASE WHEN v.status IN ('tier1_approved','tier2_approved') THEN u.manager_id END,
       CASE WHEN v.status IN ('tier1_approved','tier2_approved') THEN now()-interval '2 days' END,
       CASE WHEN v.status='tier2_approved' THEN c.admin_id END,CASE WHEN v.status='tier2_approved' THEN now()-interval '1 day' END,
       v.number,CASE WHEN v.status='tier2_approved' THEN 'paid' ELSE 'unpaid' END,
       CASE WHEN v.status='tier2_approved' THEN c.admin_id END,CASE WHEN v.status='tier2_approved' THEN now()-interval '4 hours' END
FROM demo_context c JOIN (VALUES
    ('d1000000-0000-4000-8000-000000005501','00000000-0000-0000-0000-000000000026',0,4900,'tier2_approved','DEMO-CLM-2026-001'),
    ('d1000000-0000-4000-8000-000000005502','00000000-0000-0000-0000-000000000025',32,2762,'submitted','DEMO-CLM-2026-002'),
    ('d1000000-0000-4000-8000-000000005503','00000000-0000-0000-0000-000000000024',18,144,'draft','DEMO-CLM-2026-003')
) AS v(id,uid,km,amount,status,number) ON true JOIN users u ON u.id=v.uid::uuid
ON CONFLICT (id) DO NOTHING;

INSERT INTO claim_items(org_id,claim_id,expense_id,decision,remarks)
SELECT c.org_id,c.id,e.id,v.decision,v.remarks FROM claims c JOIN expenses e ON e.user_id=c.user_id
JOIN (VALUES
    ('d1000000-0000-4000-8000-000000005501','approved','Verified against approved travel.'),
    ('d1000000-0000-4000-8000-000000005502','pending','Included in the submitted claim.'),
    ('d1000000-0000-4000-8000-000000005503','pending','Draft claim item.')
) AS v(number,decision,remarks) ON c.claim_number=v.number
WHERE e.id IN ('d1000000-0000-4000-8000-000000005401','d1000000-0000-4000-8000-000000005402','d1000000-0000-4000-8000-000000005411','d1000000-0000-4000-8000-000000005412','d1000000-0000-4000-8000-000000005413','d1000000-0000-4000-8000-000000005414','d1000000-0000-4000-8000-000000005415')
ON CONFLICT (claim_id,expense_id) DO NOTHING;

-- Weekly timesheet submissions and project time entries.
INSERT INTO timesheet_submissions(id,workspace_id,org_id,user_id,week_start,status,total_hours,submitted_by,decided_by,decided_at,remarks)
SELECT v.id::uuid,c.workspace_id,u.org_id,u.id,date_trunc('week',CURRENT_DATE)::date,v.status,v.hours,u.id,
       CASE WHEN v.status='approved' THEN u.manager_id END,CASE WHEN v.status='approved' THEN now()-interval '2 hours' END,v.remarks
FROM demo_context c JOIN (VALUES
    ('d1000000-0000-4000-8000-000000006201','00000000-0000-0000-0000-000000000024','approved',16,'Customer meetings and quotation work.'),
    ('d1000000-0000-4000-8000-000000006202','00000000-0000-0000-0000-000000000025','submitted',16,'Drive modernization and instrumentation.'),
    ('d1000000-0000-4000-8000-000000006203','00000000-0000-0000-0000-000000000026','approved',8,'RO-plant technical proposal.'),
    ('d1000000-0000-4000-8000-000000006204','00000000-0000-0000-0000-000000000027','submitted',8,'Green Energy site assessment.')
) AS v(id,uid,status,hours,remarks) ON true JOIN users u ON u.id=v.uid::uuid
ON CONFLICT (org_id,user_id,week_start) DO NOTHING;

INSERT INTO timesheets(id,org_id,user_id,project_id,work_date,hours,description,status,approved_by,approved_at,submission_id)
SELECT v.id::uuid,u.org_id,u.id,v.project::uuid,date_trunc('week',CURRENT_DATE)::date+v.day,v.hours,v.description,v.status::entry_status,
       CASE WHEN v.status='approved' THEN u.manager_id END,CASE WHEN v.status='approved' THEN now()-interval '2 hours' END,ts.id
FROM (VALUES
    ('d1000000-0000-4000-8000-000000006301','00000000-0000-0000-0000-000000000024','d1000000-0000-4000-8000-000000003005',0,8,'approved','Valve-contract commercial review'),
    ('d1000000-0000-4000-8000-000000006302','00000000-0000-0000-0000-000000000024','d1000000-0000-4000-8000-000000003001',1,8,'approved','Solar handover documentation'),
    ('d1000000-0000-4000-8000-000000006303','00000000-0000-0000-0000-000000000025','d1000000-0000-4000-8000-000000003002',0,8,'submitted','Drive compatibility analysis'),
    ('d1000000-0000-4000-8000-000000006304','00000000-0000-0000-0000-000000000025','d1000000-0000-4000-8000-000000003006',1,8,'submitted','Instrumentation quotation preparation'),
    ('d1000000-0000-4000-8000-000000006305','00000000-0000-0000-0000-000000000026','d1000000-0000-4000-8000-000000003003',0,8,'approved','RO-plant proposal and sizing'),
    ('d1000000-0000-4000-8000-000000006306','00000000-0000-0000-0000-000000000027','d1000000-0000-4000-8000-000000003007',0,8,'submitted','Water-system site assessment')
) AS v(id,uid,project,day,hours,status,description) JOIN users u ON u.id=v.uid::uuid
JOIN timesheet_submissions ts ON ts.user_id=u.id AND ts.week_start=date_trunc('week',CURRENT_DATE)::date
ON CONFLICT (user_id,project_id,work_date) DO NOTHING;

-- Leave requests in each meaningful approval state.
INSERT INTO leave_requests(id,org_id,user_id,leave_type_id,from_day,to_day,session,days,reason,status,lead_by,lead_at,hr_by,hr_at,remarks)
SELECT v.id::uuid,u.org_id,u.id,lt.id,CURRENT_DATE+v.start_offset,CURRENT_DATE+v.end_offset,v.session::leave_session,v.days,v.reason,v.status::leave_status,
       CASE WHEN v.status IN ('pending_hr','approved','rejected') THEN u.manager_id END,
       CASE WHEN v.status IN ('pending_hr','approved','rejected') THEN now()-interval '2 days' END,
       CASE WHEN v.status IN ('approved','rejected') THEN c.admin_id END,
       CASE WHEN v.status IN ('approved','rejected') THEN now()-interval '1 day' END,v.remarks
FROM demo_context c JOIN (VALUES
    ('d1000000-0000-4000-8000-000000007001','00000000-0000-0000-0000-000000000024','CL',12,12,'full',1,'Family function.','pending_lead','Waiting for lead approval.'),
    ('d1000000-0000-4000-8000-000000007002','00000000-0000-0000-0000-000000000025','EL',20,22,'full',3,'Planned personal travel.','pending_hr','Lead approved; HR review pending.'),
    ('d1000000-0000-4000-8000-000000007003','00000000-0000-0000-0000-000000000026','SL',-10,-9,'full',2,'Medical recovery.','approved','Approved with supporting documents.'),
    ('d1000000-0000-4000-8000-000000007004','00000000-0000-0000-0000-000000000027','OH',18,18,'full',1,'Optional holiday request.','approved','Approved by lead and HR.'),
    ('d1000000-0000-4000-8000-000000007005','00000000-0000-0000-0000-000000000024','CL',-20,-20,'second_half',0.5,'Personal appointment.','approved','Half-day leave approved.'),
    ('d1000000-0000-4000-8000-000000007006','00000000-0000-0000-0000-000000000025','CL',15,16,'full',2,'Personal work.','rejected','Critical customer delivery scheduled.')
) AS v(id,uid,code,start_offset,end_offset,session,days,reason,status,remarks) ON true
JOIN users u ON u.id=v.uid::uuid JOIN leave_types lt ON lt.org_id=c.root_org_id AND lt.code=v.code
ON CONFLICT (id) DO NOTHING;

-- Salary structures and mathematically consistent November payslips.
INSERT INTO salary_structures(org_id,user_id,basic,hra,conveyance,medical,special,pf,professional_tax,effective_from)
SELECT u.org_id,u.id,v.basic,v.hra,1600,1250,v.special,v.pf,200,'2026-01-01'
FROM (VALUES
    ('00000000-0000-0000-0000-000000000021',45000,18000,12000,3600),
    ('00000000-0000-0000-0000-000000000022',32000,12800,7000,3000),
    ('00000000-0000-0000-0000-000000000023',32000,12800,7000,3000),
    ('00000000-0000-0000-0000-000000000024',24000,9600,5800,2400),
    ('00000000-0000-0000-0000-000000000025',26000,10400,6200,2600),
    ('00000000-0000-0000-0000-000000000026',25000,10000,6000,2500),
    ('00000000-0000-0000-0000-000000000027',24000,9600,5800,2400)
) AS v(uid,basic,hra,special,pf) JOIN users u ON u.id=v.uid::uuid
ON CONFLICT (user_id,effective_from) DO NOTHING;

INSERT INTO payslips(id,org_id,user_id,month,working_days,present_days,leave_days,lop_days,gross,lop_amount,total_deductions,net_pay,status,generated_by,finalized_by,finalized_at,payslip_number)
SELECT v.id::uuid,u.org_id,u.id,date_trunc('month',CURRENT_DATE)::date-interval '1 month',22,21,1,0,
       ss.basic+ss.hra+ss.conveyance+ss.medical+ss.special,0,ss.pf+ss.professional_tax,
       ss.basic+ss.hra+ss.conveyance+ss.medical+ss.special-ss.pf-ss.professional_tax,
       v.status::payslip_status,c.admin_id,CASE WHEN v.status='finalized' THEN c.admin_id END,
       CASE WHEN v.status='finalized' THEN now()-interval '1 day' END,'DEMO-PS-202611-'||u.employee_code
FROM demo_context c JOIN users u ON u.email IN ('anitha@saportal.local','bala@saportal.local','chandru@saportal.local','divya@saportal.local')
JOIN salary_structures ss ON ss.user_id=u.id
JOIN (VALUES ('d1000000-0000-4000-8000-000000007101','00000000-0000-0000-0000-000000000024','finalized'),
             ('d1000000-0000-4000-8000-000000007102','00000000-0000-0000-0000-000000000025','finalized'),
             ('d1000000-0000-4000-8000-000000007103','00000000-0000-0000-0000-000000000026','draft'),
             ('d1000000-0000-4000-8000-000000007104','00000000-0000-0000-0000-000000000027','finalized')) AS v(id,uid,status) ON u.id=v.uid::uuid
ON CONFLICT (user_id,month) DO NOTHING;

-- Reusable quotation template and linked quotation snapshots.
INSERT INTO quotation_templates(id,workspace_id,name,description,config,is_default,is_active,created_by,updated_by)
SELECT 'd1000000-0000-4000-8000-000000008001',c.workspace_id,'Demo Industrial Proposal',
       'Professional industrial quotation with commercial terms and signature block.',
       '{"document_title":"Industrial Solution Quotation","company_name":"SA Group","company_subtitle":"Engineering, Automation & Renewable Energy","accent_color":"#C81E32","layout":"modern","table_style":"striped","page_size":"A4","currency_code":"INR","validity_days":30,"header_note":"Prepared for your engineering and procurement review.","footer_note":"Thank you for choosing SA Group.","terms":["Prices are exclusive of applicable statutory taxes unless stated otherwise.","Delivery schedules are confirmed after purchase-order acceptance.","This quotation is valid for 30 days."],"show_item_code":true,"show_opportunity":true,"show_salesperson":true,"show_custom_fields":true,"show_signature":true,"signature_label":"Authorized signatory"}'::jsonb,
       false,true,c.admin_id,c.admin_id FROM demo_context c
ON CONFLICT DO NOTHING;

INSERT INTO quotations(id,org_id,project_id,quote_number,status,total,created_by,template_id,template_snapshot)
SELECT v.id::uuid,p.org_id,p.id,v.number,v.status,p.target_value,p.salesperson_id,qt.id,qt.config
FROM (VALUES
    ('d1000000-0000-4000-8000-000000008101','d1000000-0000-4000-8000-000000003002','DEMO-QT-2026-001','sent'),
    ('d1000000-0000-4000-8000-000000008102','d1000000-0000-4000-8000-000000003003','DEMO-QT-2026-002','draft'),
    ('d1000000-0000-4000-8000-000000008103','d1000000-0000-4000-8000-000000003005','DEMO-QT-2026-003','accepted'),
    ('d1000000-0000-4000-8000-000000008104','d1000000-0000-4000-8000-000000003006','DEMO-QT-2026-004','sent')
) AS v(id,project,number,status) JOIN projects p ON p.id=v.project::uuid
JOIN quotation_templates qt ON qt.id='d1000000-0000-4000-8000-000000008001'
ON CONFLICT (org_id,quote_number) DO NOTHING;

INSERT INTO quotation_items(id,quotation_id,item_id,item_name,item_code,qty,unit_price,line_total)
SELECT v.id::uuid,q.id,pm.id,pm.name,pm.item_code,oi.qty,oi.unit_price,oi.qty*oi.unit_price
FROM (VALUES
    ('d1000000-0000-4000-8000-000000008201','d1000000-0000-4000-8000-000000008101','d1000000-0000-4000-8000-000000003002'),
    ('d1000000-0000-4000-8000-000000008202','d1000000-0000-4000-8000-000000008102','d1000000-0000-4000-8000-000000003003'),
    ('d1000000-0000-4000-8000-000000008203','d1000000-0000-4000-8000-000000008103','d1000000-0000-4000-8000-000000003005'),
    ('d1000000-0000-4000-8000-000000008204','d1000000-0000-4000-8000-000000008104','d1000000-0000-4000-8000-000000003006')
) AS v(id,quote,project) JOIN quotations q ON q.id=v.quote::uuid
JOIN opportunity_items oi ON oi.project_id=v.project::uuid JOIN product_master pm ON pm.id=oi.item_id
ON CONFLICT (id) DO NOTHING;

-- Sales orders, payments and skill-aware service dispatch.
INSERT INTO sales_orders(id,org_id,order_number,customer_org_id,project_id,owner_id,status,subtotal,discount,tax,total,paid_amount,payment_status,notes,idempotency_key,created_by)
SELECT v.id::uuid,p.org_id,v.number,p.customer_org_id,p.id,p.salesperson_id,v.status,v.subtotal,v.discount,v.tax,v.total,v.paid,v.payment_status,v.notes,v.id::text,p.salesperson_id
FROM (VALUES
    ('d1000000-0000-4000-8000-000000009001','d1000000-0000-4000-8000-000000003001','DEMO-SO-2026-001','completed',240000,0,43200,283200,283200,'paid','Rooftop solar supply order.'),
    ('d1000000-0000-4000-8000-000000009002','d1000000-0000-4000-8000-000000003002','DEMO-SO-2026-002','dispatched',104000,4000,18000,118000,50000,'partially_paid','First drive batch dispatched.'),
    ('d1000000-0000-4000-8000-000000009003','d1000000-0000-4000-8000-000000003007','DEMO-SO-2026-003','confirmed',68000,0,12240,80240,0,'unpaid','Water-softener pilot order.'),
    ('d1000000-0000-4000-8000-000000009004','d1000000-0000-4000-8000-000000003004','DEMO-SO-2026-004','draft',380000,10000,66600,436600,0,'unpaid','Draft PLC-panel order for review.')
) AS v(id,project,number,status,subtotal,discount,tax,total,paid,payment_status,notes) JOIN projects p ON p.id=v.project::uuid
ON CONFLICT (org_id,order_number) DO NOTHING;

INSERT INTO sales_order_items(id,org_id,order_id,product_id,item_name,item_code,quantity,unit_price,line_total)
SELECT v.id::uuid,so.org_id,so.id,pm.id,pm.name,pm.item_code,v.quantity,v.unit_price,v.quantity*v.unit_price
FROM (VALUES
    ('d1000000-0000-4000-8000-000000009101','d1000000-0000-4000-8000-000000009001','d1000000-0000-4000-8000-000000002005',10,24000),
    ('d1000000-0000-4000-8000-000000009102','d1000000-0000-4000-8000-000000009002','d1000000-0000-4000-8000-000000002002',2,52000),
    ('d1000000-0000-4000-8000-000000009103','d1000000-0000-4000-8000-000000009003','d1000000-0000-4000-8000-000000002007',1,68000),
    ('d1000000-0000-4000-8000-000000009104','d1000000-0000-4000-8000-000000009004','d1000000-0000-4000-8000-000000002004',1,380000)
) AS v(id,order_id,product,quantity,unit_price) JOIN sales_orders so ON so.id=v.order_id::uuid JOIN product_master pm ON pm.id=v.product::uuid
ON CONFLICT (id) DO NOTHING;

INSERT INTO payments(id,org_id,order_id,amount,method,reference,collected_by,idempotency_key,notes)
SELECT v.id::uuid,so.org_id,so.id,v.amount,v.method,v.reference,c.admin_id,v.id::text,v.notes
FROM demo_context c JOIN (VALUES
    ('d1000000-0000-4000-8000-000000009201','d1000000-0000-4000-8000-000000009001',283200,'bank_transfer','DEMO-UTR-001','Full payment received.'),
    ('d1000000-0000-4000-8000-000000009202','d1000000-0000-4000-8000-000000009002',50000,'upi','DEMO-UPI-002','Advance payment received.')
) AS v(id,order_id,amount,method,reference,notes) ON true JOIN sales_orders so ON so.id=v.order_id::uuid
ON CONFLICT (org_id,idempotency_key) DO NOTHING;

INSERT INTO user_skills(id,org_id,user_id,skill,proficiency)
SELECT v.id::uuid,u.org_id,u.id,v.skill,v.proficiency FROM (VALUES
    ('d1000000-0000-4000-8000-000000009301','00000000-0000-0000-0000-000000000024','solar commissioning',4),
    ('d1000000-0000-4000-8000-000000009302','00000000-0000-0000-0000-000000000025','industrial drives',5),
    ('d1000000-0000-4000-8000-000000009303','00000000-0000-0000-0000-000000000026','water treatment',4),
    ('d1000000-0000-4000-8000-000000009304','00000000-0000-0000-0000-000000000027','solar commissioning',4)
) AS v(id,uid,skill,proficiency) JOIN users u ON u.id=v.uid::uuid
ON CONFLICT (user_id,skill) DO NOTHING;

INSERT INTO service_orders(id,org_id,service_number,customer_org_id,project_id,title,description,priority,status,required_skills,scheduled_start,scheduled_end,assignee_id,location_text,latitude,longitude,resolution,created_by)
SELECT v.id::uuid,p.org_id,v.number,p.customer_org_id,p.id,v.title,v.description,v.priority,v.status,v.skills::jsonb,
       now()+v.start_hours*interval '1 hour',now()+v.end_hours*interval '1 hour',v.assignee::uuid,v.location,v.lat,v.lng,v.resolution,c.admin_id
FROM demo_context c JOIN (VALUES
    ('d1000000-0000-4000-8000-00000000a001','d1000000-0000-4000-8000-000000003001','DEMO-SRV-2026-001','Solar plant preventive maintenance','Inspect modules, inverter logs and generation performance.','normal','scheduled','["solar commissioning"]',24,28,'00000000-0000-0000-0000-000000000024','L&T Manapakkam, Chennai',13.0213,80.1831,''),
    ('d1000000-0000-4000-8000-00000000a002','d1000000-0000-4000-8000-000000003002','DEMO-SRV-2026-002','VFD commissioning support','Configure drive parameters and complete load testing.','high','in_progress','["industrial drives"]',-3,4,'00000000-0000-0000-0000-000000000025','TVS Hosur Plant',12.7409,77.8253,''),
    ('d1000000-0000-4000-8000-00000000a003','d1000000-0000-4000-8000-000000003003','DEMO-SRV-2026-003','RO membrane performance audit','Measure pressure, flow and treated-water quality.','normal','unassigned','["water treatment"]',48,52,NULL,'Kaveri Ambattur Plant',13.1143,80.1481,''),
    ('d1000000-0000-4000-8000-00000000a004','d1000000-0000-4000-8000-000000003008','DEMO-SRV-2026-004','Inverter health check','Remote and on-site inverter diagnostics.','low','completed','["solar commissioning"]',-72,-68,'00000000-0000-0000-0000-000000000027','Green Energy Coimbatore',11.0168,76.9558,'Firmware updated and generation verified.')
) AS v(id,project,number,title,description,priority,status,skills,start_hours,end_hours,assignee,location,lat,lng,resolution) ON true JOIN projects p ON p.id=v.project::uuid
ON CONFLICT (org_id,service_number) DO NOTHING;

-- Dynamic module, records and automation for the Module Builder demonstration.
INSERT INTO custom_modules(id,org_id,slug,singular_label,plural_label,icon,description,fields,created_by)
SELECT 'd1000000-0000-4000-8000-00000000b001',c.root_org_id,'demo_assets','Demo Asset','Demo Assets','layers',
       'Configurable customer assets used to demonstrate dynamic modules and automation.',
       '[{"name":"asset_name","label":"Asset name","type":"text","required":true,"sort_order":1},{"name":"serial_number","label":"Serial number","type":"text","required":true,"sort_order":2},{"name":"health_score","label":"Health score","type":"number","required":true,"sort_order":3},{"name":"priority","label":"Priority","type":"select","required":true,"options":["Low","Medium","High"],"sort_order":4}]'::jsonb,c.admin_id
FROM demo_context c ON CONFLICT (org_id,slug) DO NOTHING;

INSERT INTO custom_records(id,org_id,module_id,owner_id,status,data,idempotency_key,created_by,updated_by)
SELECT v.id::uuid,c.root_org_id,cm.id,v.owner::uuid,v.status,v.data::jsonb,v.id::text,c.admin_id,c.admin_id
FROM demo_context c JOIN custom_modules cm ON cm.id='d1000000-0000-4000-8000-00000000b001'
CROSS JOIN (VALUES
    ('d1000000-0000-4000-8000-00000000b101','00000000-0000-0000-0000-000000000024','active','{"asset_name":"Rooftop Inverter A","serial_number":"INV-A-1001","health_score":96,"priority":"Low"}'),
    ('d1000000-0000-4000-8000-00000000b102','00000000-0000-0000-0000-000000000025','qualified','{"asset_name":"Assembly Line VFD","serial_number":"VFD-B-2002","health_score":82,"priority":"Medium"}'),
    ('d1000000-0000-4000-8000-00000000b103','00000000-0000-0000-0000-000000000026','active','{"asset_name":"RO Plant Membrane Skid","serial_number":"RO-C-3003","health_score":68,"priority":"High"}'),
    ('d1000000-0000-4000-8000-00000000b104','00000000-0000-0000-0000-000000000027','active','{"asset_name":"Solar Monitoring Unit","serial_number":"SMU-D-4004","health_score":91,"priority":"Low"}')
) AS v(id,owner,status,data) ON CONFLICT (org_id,idempotency_key) DO NOTHING;

INSERT INTO automation_rules(id,org_id,module_id,name,event,condition_field,condition_operator,condition_value,action,action_value,priority,created_by)
SELECT 'd1000000-0000-4000-8000-00000000b201',c.root_org_id,cm.id,'Flag low-health assets','create','health_score','lt','75','set_status','attention_required',10,c.admin_id
FROM demo_context c JOIN custom_modules cm ON cm.id='d1000000-0000-4000-8000-00000000b001'
ON CONFLICT (id) DO NOTHING;

-- In-app notifications; no email or WhatsApp delivery is falsely marked as sent.
INSERT INTO notifications(id,org_id,user_id,kind,title,body,link,read_at,created_at)
SELECT v.id::uuid,c.root_org_id,v.recipient::uuid,v.kind::notification_kind,v.title,v.body,v.link,
       CASE WHEN v.read THEN now()-interval '1 hour' END,now()-v.age*interval '1 hour'
FROM demo_context c CROSS JOIN (VALUES
    ('d1000000-0000-4000-8000-00000000c001',(SELECT admin_id FROM demo_context),'approval','Opportunity approval requested','Kaveri Water Treatment Expansion requires management approval.','/opportunities',2,false),
    ('d1000000-0000-4000-8000-00000000c002',(SELECT admin_id FROM demo_context),'claim_status','Expense claim paid','DEMO-CLM-2026-001 has been marked as paid.','/claims',5,true),
    ('d1000000-0000-4000-8000-00000000c003','00000000-0000-0000-0000-000000000024','follow_up','Customer follow-up due','Submit the revised Kaveri control-valve quotation.','/opportunities',1,false),
    ('d1000000-0000-4000-8000-00000000c004','00000000-0000-0000-0000-000000000025','attendance_approval','Attendance approved','Your recent site-visit attendance has been approved.','/attendance',8,false),
    ('d1000000-0000-4000-8000-00000000c005','00000000-0000-0000-0000-000000000026','leave_status','Leave request approved','Your sick-leave request has been approved.','/leaves',12,true),
    ('d1000000-0000-4000-8000-00000000c006','00000000-0000-0000-0000-000000000027','reminder','Timesheet submitted','Your current-week timesheet is awaiting review.','/timesheets',3,false),
    ('d1000000-0000-4000-8000-00000000c007',(SELECT admin_id FROM demo_context),'task','Service dispatch requires assignment','RO membrane performance audit is currently unassigned.','/service-orders',4,false)
) AS v(id,recipient,kind,title,body,link,age,read)
ON CONFLICT (id) DO NOTHING;

-- Small, truthful audit trail for the seeded demonstration records.
INSERT INTO audit_logs(org_id,entity,entity_id,action,actor_id,new_val)
SELECT c.sales_org_id,'opportunity',p.id,'demo.seeded',c.admin_id,jsonb_build_object('name',p.name,'source','complete demo seed')
FROM demo_context c JOIN projects p ON p.id IN ('d1000000-0000-4000-8000-000000003001','d1000000-0000-4000-8000-000000003002','d1000000-0000-4000-8000-000000003003')
WHERE NOT EXISTS (SELECT 1 FROM audit_logs a WHERE a.entity='opportunity' AND a.entity_id=p.id AND a.action='demo.seeded');

COMMIT;

-- Concise verification summary.
SELECT 'Demo users' AS dataset, count(*)::text AS rows FROM users WHERE email IN ('suresh@saportal.local','latha@saportal.local','karthik@saportal.local','anitha@saportal.local','bala@saportal.local','chandru@saportal.local','divya@saportal.local')
UNION ALL SELECT 'Demo opportunities',count(*)::text FROM projects WHERE opportunity_number LIKE 'DEMO-OPP-%'
UNION ALL SELECT 'Demo attendance rows',count(*)::text FROM daily_logs d JOIN users u ON u.id=d.user_id WHERE u.email IN ('anitha@saportal.local','bala@saportal.local','chandru@saportal.local','divya@saportal.local')
UNION ALL SELECT 'Demo visits',count(*)::text FROM visits WHERE id BETWEEN 'd1000000-0000-4000-8000-000000005101' AND 'd1000000-0000-4000-8000-000000005106'
UNION ALL SELECT 'Demo claims',count(*)::text FROM claims WHERE claim_number LIKE 'DEMO-CLM-%'
UNION ALL SELECT 'Demo payslips',count(*)::text FROM payslips WHERE payslip_number LIKE 'DEMO-PS-%'
UNION ALL SELECT 'Demo quotations',count(*)::text FROM quotations WHERE quote_number LIKE 'DEMO-QT-%'
UNION ALL SELECT 'Demo orders',count(*)::text FROM sales_orders WHERE order_number LIKE 'DEMO-SO-%'
UNION ALL SELECT 'Demo service orders',count(*)::text FROM service_orders WHERE service_number LIKE 'DEMO-SRV-%'
UNION ALL SELECT 'Demo dynamic records',count(*)::text FROM custom_records WHERE idempotency_key LIKE 'd1000000-%';
