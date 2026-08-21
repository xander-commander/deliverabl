class AddAutonomousBuildEnabledToProjects < ActiveRecord::Migration[8.1]
  def change
    add_column :projects, :autonomous_build_enabled, :boolean, null: false, default: false
  end
end
