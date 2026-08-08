class DefaultProjectsToViewOnly < ActiveRecord::Migration[8.1]
  def up
    change_column_default :projects, :client_access, from: 1, to: 0
  end

  def down
    change_column_default :projects, :client_access, from: 0, to: 1
  end
end
