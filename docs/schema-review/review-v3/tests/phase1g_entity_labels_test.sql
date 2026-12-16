BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path=public,extensions;
SELECT plan(31);

SELECT has_table('public','entity_label_registry','approved entity label identifiers have a system registry');
SELECT has_table('public','organization_entity_labels','organizations store label overrides');
SELECT hasnt_table('public','activities','label configuration does not create an activities entity');
SELECT hasnt_table('public','tasks','label configuration does not create a tasks entity');
SELECT has_pk('public','organization_entity_labels','organization and entity type uniquely identify each override');
SELECT has_trigger('public','organization_entity_labels','guard_entity_label_override','noncustomizable labels are protected');
SELECT ok((SELECT c.relrowsecurity AND c.relforcerowsecurity FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='public' AND c.relname='organization_entity_labels'),'label overrides force row-level security');
SELECT is((SELECT count(*)::int FROM public.entity_label_registry),11,'only the approved stable entity identifiers are registered');
SELECT is((SELECT customizable FROM public.entity_label_registry WHERE entity_type='activity:note'),true,'note label is configurable as an activity subtype');
SELECT is((SELECT customizable FROM public.entity_label_registry WHERE entity_type='contacts'),false,'contact label is fixed');

INSERT INTO auth.users(id,aud,role,email) VALUES
 ('a7000000-0000-4000-8000-000000000001','authenticated','authenticated','phase1g-owner-a@test.invalid'),
 ('a7000000-0000-4000-8000-000000000002','authenticated','authenticated','phase1g-admin-a@test.invalid'),
 ('a7000000-0000-4000-8000-000000000003','authenticated','authenticated','phase1g-manager-a@test.invalid'),
 ('b8000000-0000-4000-8000-000000000001','authenticated','authenticated','phase1g-owner-b@test.invalid');
INSERT INTO public.organizations(id,name,slug) VALUES
 ('a7000000-0000-4000-8000-000000000001','Phase 1G A','phase1g-a'),
 ('b8000000-0000-4000-8000-000000000001','Phase 1G B','phase1g-b');
INSERT INTO public.organization_memberships(org_id,auth_user_id,role,status) VALUES
 ('a7000000-0000-4000-8000-000000000001','a7000000-0000-4000-8000-000000000001','owner','active'),
 ('a7000000-0000-4000-8000-000000000001','a7000000-0000-4000-8000-000000000002','admin','active'),
 ('a7000000-0000-4000-8000-000000000001','a7000000-0000-4000-8000-000000000003','manager','active'),
 ('b8000000-0000-4000-8000-000000000001','b8000000-0000-4000-8000-000000000001','owner','active');

SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub='a7000000-0000-4000-8000-000000000001';
SELECT is((SELECT count(*)::int FROM public.organization_entity_labels WHERE org_id='a7000000-0000-4000-8000-000000000001'),0,'application defaults require no per-organization database rows');
SELECT lives_ok($$INSERT INTO public.organization_entity_labels(org_id,entity_type,singular_label,plural_label) VALUES('a7000000-0000-4000-8000-000000000001','accounts','Client','Clients')$$,'owner can create a permitted override');
SELECT is((SELECT singular_label||'|'||plural_label FROM public.organization_entity_labels WHERE org_id='a7000000-0000-4000-8000-000000000001' AND entity_type='accounts'),'Client|Clients','singular and plural labels are stored together');
SELECT throws_ok($$INSERT INTO public.organization_entity_labels(org_id,entity_type,singular_label,plural_label) VALUES('a7000000-0000-4000-8000-000000000001','accounts','Buyer','Buyers')$$,'23505',NULL,'duplicate override for one organization and entity is rejected');
SELECT throws_ok($$INSERT INTO public.organization_entity_labels(org_id,entity_type,singular_label,plural_label) VALUES('a7000000-0000-4000-8000-000000000001','contacts','Person','People')$$,'23514',NULL,'fixed entity label cannot be overridden');
SELECT throws_ok($$INSERT INTO public.organization_entity_labels(org_id,entity_type,singular_label,plural_label) VALUES('a7000000-0000-4000-8000-000000000001','arbitrary_type','Thing','Things')$$,'23514',NULL,'unregistered entity type is rejected');
SELECT throws_ok($$INSERT INTO public.organization_entity_labels(org_id,entity_type,singular_label,plural_label) VALUES('a7000000-0000-4000-8000-000000000001','projects','  ','Jobs')$$,'23514',NULL,'blank labels are rejected');
SELECT throws_ok($$INSERT INTO public.organization_entity_labels(org_id,entity_type,singular_label,plural_label) VALUES('a7000000-0000-4000-8000-000000000001','projects',repeat('x',65),'Jobs')$$,'23514',NULL,'overlong labels are rejected');
SELECT throws_ok($$INSERT INTO public.organization_entity_labels(org_id,entity_type,singular_label,plural_label) VALUES('a7000000-0000-4000-8000-000000000001','projects',E'bad\nlabel','Jobs')$$,'23514',NULL,'control characters are rejected');

SET LOCAL request.jwt.claim.sub='a7000000-0000-4000-8000-000000000003';
SELECT throws_ok($$INSERT INTO public.organization_entity_labels(org_id,entity_type,singular_label,plural_label) VALUES('a7000000-0000-4000-8000-000000000001','projects','Job','Jobs')$$,'42501',NULL,'manager cannot modify organization labels');
SELECT is((SELECT count(*)::int FROM public.organization_entity_labels WHERE org_id='a7000000-0000-4000-8000-000000000001'),1,'manager can read same-organization labels');

SET LOCAL request.jwt.claim.sub='b8000000-0000-4000-8000-000000000001';
SELECT is_empty($$SELECT entity_type FROM public.organization_entity_labels WHERE org_id='a7000000-0000-4000-8000-000000000001'$$,'other organization cannot read label overrides');
SELECT throws_ok($$INSERT INTO public.organization_entity_labels(org_id,entity_type,singular_label,plural_label) VALUES('a7000000-0000-4000-8000-000000000001','projects','Job','Jobs')$$,'42501',NULL,'other organization cannot write label overrides');
SELECT is((SELECT count(*)::int FROM public.organization_entity_labels WHERE org_id='b8000000-0000-4000-8000-000000000001'),0,'other organization does not receive copied defaults');

SET LOCAL request.jwt.claim.sub='a7000000-0000-4000-8000-000000000002';
SELECT lives_ok($$UPDATE public.organization_entity_labels SET singular_label='Customer',plural_label='Customers' WHERE org_id='a7000000-0000-4000-8000-000000000001' AND entity_type='accounts'$$,'organization admin can update labels');
SELECT throws_ok($$UPDATE public.organization_entity_labels SET org_id='b8000000-0000-4000-8000-000000000001' WHERE org_id='a7000000-0000-4000-8000-000000000001' AND entity_type='accounts'$$,'42501',NULL,'organization identifier cannot be changed');
SELECT throws_ok($$UPDATE public.organization_entity_labels SET entity_type='proposals' WHERE org_id='a7000000-0000-4000-8000-000000000001' AND entity_type='accounts'$$,'42501',NULL,'stable entity identifier cannot be changed');
SELECT is((SELECT count(*)::int FROM public.audit_events WHERE org_id='a7000000-0000-4000-8000-000000000001' AND action IN ('entity_label_override_created','entity_label_override_updated')),2,'create and update operations are audited');
SELECT lives_ok($$DELETE FROM public.organization_entity_labels WHERE org_id='a7000000-0000-4000-8000-000000000001' AND entity_type='accounts'$$,'organization admin can remove an override');
SELECT is((SELECT count(*)::int FROM public.audit_events WHERE org_id='a7000000-0000-4000-8000-000000000001' AND action='entity_label_override_deleted'),1,'override removal is audited');
SELECT throws_ok($$UPDATE public.entity_label_registry SET customizable=true WHERE entity_type='contacts'$$,'42501',NULL,'authenticated admin cannot modify the system registry');
RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
