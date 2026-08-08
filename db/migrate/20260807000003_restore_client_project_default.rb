class RestoreClientProjectDefault < ActiveRecord::Migration[8.1]
  def change
    change_column_default :projects, :project_kind, from: 1, to: 0
  end
end
