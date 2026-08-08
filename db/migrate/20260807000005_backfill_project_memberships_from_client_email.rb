class BackfillProjectMembershipsFromClientEmail < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL
      INSERT INTO project_memberships (project_id, email, role, created_at, updated_at)
      SELECT projects.id, lower(projects.client_email),
             CASE WHEN projects.client_access = 1 THEN 1 ELSE 0 END,
             CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
      FROM projects
      WHERE projects.client_email IS NOT NULL
        AND projects.client_email <> ''
        AND NOT EXISTS (
          SELECT 1 FROM project_memberships
          WHERE project_memberships.project_id = projects.id
            AND lower(project_memberships.email) = lower(projects.client_email)
        )
    SQL
  end

  def down
    execute <<~SQL
      DELETE FROM project_memberships
      USING projects
      WHERE project_memberships.project_id = projects.id
        AND lower(project_memberships.email) = lower(projects.client_email)
    SQL
  end
end
