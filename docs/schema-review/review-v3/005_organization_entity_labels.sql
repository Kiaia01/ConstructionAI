-- Phase 1G | Tenant-controlled display labels for approved entity identifiers.
-- Apply after 001-004 in the candidate schema. This does not alter the CRM API.
BEGIN;

-- This global allowlist lets the database reject unknown and fixed identifiers.
-- Display defaults remain in the application registry; organizations store only
-- overrides in organization_entity_labels.
CREATE TABLE public.entity_label_registry (
 entity_type text PRIMARY KEY,
 customizable boolean NOT NULL,
 CHECK(entity_type ~ '^[a-z][a-z0-9:_]*$')
);
INSERT INTO public.entity_label_registry(entity_type,customizable) VALUES
 ('accounts',true),('projects',true),('estimates',true),('proposals',true),
 ('documents',true),('activities',true),('activity:note',true),('tasks',true),
 ('contacts',false),('employees',false),('users',false);

CREATE TABLE public.organization_entity_labels (
 org_id uuid NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
 entity_type text NOT NULL REFERENCES public.entity_label_registry(entity_type) ON DELETE RESTRICT,
 singular_label text NOT NULL,
 plural_label text NOT NULL,
 created_at timestamptz NOT NULL DEFAULT now(),
 updated_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(org_id,entity_type),
 CHECK(singular_label=btrim(singular_label) AND char_length(singular_label) BETWEEN 1 AND 64 AND singular_label !~ '[[:cntrl:]]'),
 CHECK(plural_label=btrim(plural_label) AND char_length(plural_label) BETWEEN 1 AND 64 AND plural_label !~ '[[:cntrl:]]')
);

ALTER TABLE public.entity_label_registry ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.entity_label_registry FORCE ROW LEVEL SECURITY;
CREATE POLICY entity_label_registry_member_read ON public.entity_label_registry
 FOR SELECT TO authenticated USING(true);

ALTER TABLE public.organization_entity_labels ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.organization_entity_labels FORCE ROW LEVEL SECURITY;
CREATE POLICY organization_entity_labels_member_read ON public.organization_entity_labels
 FOR SELECT TO authenticated USING(private.is_org_member(org_id));
CREATE POLICY organization_entity_labels_admin_insert ON public.organization_entity_labels
 FOR INSERT TO authenticated WITH CHECK(private.has_org_role(org_id,ARRAY['owner','admin']));
CREATE POLICY organization_entity_labels_admin_update ON public.organization_entity_labels
 FOR UPDATE TO authenticated USING(private.has_org_role(org_id,ARRAY['owner','admin']))
 WITH CHECK(private.has_org_role(org_id,ARRAY['owner','admin']));
CREATE POLICY organization_entity_labels_admin_delete ON public.organization_entity_labels
 FOR DELETE TO authenticated USING(private.has_org_role(org_id,ARRAY['owner','admin']));

REVOKE ALL ON public.entity_label_registry,public.organization_entity_labels FROM PUBLIC,anon,authenticated,service_role;
GRANT SELECT ON public.entity_label_registry,public.organization_entity_labels TO authenticated;
GRANT INSERT(org_id,entity_type,singular_label,plural_label),DELETE ON public.organization_entity_labels TO authenticated;
GRANT UPDATE(singular_label,plural_label) ON public.organization_entity_labels TO authenticated;

CREATE OR REPLACE FUNCTION private.guard_entity_label_override() RETURNS trigger
LANGUAGE plpgsql SET search_path='' AS $$
DECLARE v_customizable boolean;
BEGIN
 IF TG_OP='UPDATE' AND (NEW.org_id,NEW.entity_type) IS DISTINCT FROM (OLD.org_id,OLD.entity_type) THEN
  RAISE check_violation USING MESSAGE='Organization and entity identifiers are immutable';
 END IF;
 SELECT r.customizable INTO v_customizable FROM public.entity_label_registry r WHERE r.entity_type=NEW.entity_type;
 IF NOT FOUND THEN RAISE check_violation USING MESSAGE='Unknown entity label type'; END IF;
 IF NOT v_customizable THEN RAISE check_violation USING MESSAGE='This entity label is not customizable'; END IF;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION private.guard_entity_label_override() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER guard_entity_label_override BEFORE INSERT OR UPDATE ON public.organization_entity_labels
 FOR EACH ROW EXECUTE FUNCTION private.guard_entity_label_override();

CREATE OR REPLACE FUNCTION private.touch_entity_label_updated_at() RETURNS trigger
LANGUAGE plpgsql SET search_path='' AS $$
BEGIN NEW.updated_at=now(); RETURN NEW; END $$;
REVOKE ALL ON FUNCTION private.touch_entity_label_updated_at() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER touch_entity_label_updated_at BEFORE UPDATE ON public.organization_entity_labels
 FOR EACH ROW EXECUTE FUNCTION private.touch_entity_label_updated_at();

CREATE OR REPLACE FUNCTION private.audit_entity_label_override() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_org uuid; v_type text; v_action text; v_details jsonb;
BEGIN
 IF TG_OP='DELETE' THEN
  v_org:=OLD.org_id; v_type:=OLD.entity_type; v_action:='entity_label_override_deleted';
  v_details:=jsonb_build_object('entity_type',v_type,'singular_label',OLD.singular_label,'plural_label',OLD.plural_label);
  PERFORM private.audit(v_org,v_action,'organization_entity_label',NULL,v_details);
  RETURN OLD;
 ELSIF TG_OP='INSERT' THEN
  v_org:=NEW.org_id; v_type:=NEW.entity_type; v_action:='entity_label_override_created';
  v_details:=jsonb_build_object('entity_type',v_type,'singular_label',NEW.singular_label,'plural_label',NEW.plural_label);
 ELSE
  v_org:=NEW.org_id; v_type:=NEW.entity_type; v_action:='entity_label_override_updated';
  v_details:=jsonb_build_object('entity_type',v_type,'old_singular_label',OLD.singular_label,'old_plural_label',OLD.plural_label,
   'singular_label',NEW.singular_label,'plural_label',NEW.plural_label);
 END IF;
 PERFORM private.audit(v_org,v_action,'organization_entity_label',NULL,v_details);
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION private.audit_entity_label_override() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER audit_entity_label_override AFTER INSERT OR UPDATE OR DELETE ON public.organization_entity_labels
 FOR EACH ROW EXECUTE FUNCTION private.audit_entity_label_override();

COMMIT;
