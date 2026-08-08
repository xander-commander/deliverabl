class LinkExistingProjectMembershipsToUsers < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL
      UPDATE project_memberships
      SET user_id = users.id,
          updated_at = CURRENT_TIMESTAMP
      FROM users
      WHERE project_memberships.user_id IS NULL
        AND lower(project_memberships.email) = lower(users.email)
    SQL
  end

  def down
    # Membership access is keyed by email, so keeping these links is safe.
  end
end
