class MakeProjectsPrivate < ActiveRecord::Migration[8.1]
  def up
    change_column_default :projects, :visibility, from: 0, to: 1
    execute "UPDATE projects SET visibility = 1 WHERE visibility != 1"
  end

  def down
    change_column_default :projects, :visibility, from: 1, to: 0
  end
end
