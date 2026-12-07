# frozen_string_literal: true

# Maps an external directory group (LDAP DN, or the value of the SAML "groups" assertion
# attribute) to a Team + role. Consumed by the Fase 2/3 JIT provisioner -- not yet written to
# anywhere as of Fase 1, this is schema foundation plus the admin-editable mapping table.
class GroupMapping < ApplicationRecord
  belongs_to :team

  validates :external_group, presence: true, uniqueness: true
  validates :role, presence: true, inclusion: {in: Membership::ROLES}
end
