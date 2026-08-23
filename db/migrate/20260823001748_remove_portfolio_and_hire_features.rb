class RemovePortfolioAndHireFeatures < ActiveRecord::Migration[8.1]
  def change
    remove_index :projects, name: "index_projects_on_creator_id_and_show_on_portfolio"
    remove_index :projects, name: "index_projects_on_featured_on_hire"
    remove_column :projects, :show_on_portfolio, :boolean, default: false, null: false
    remove_column :projects, :featured_on_hire, :boolean, default: false, null: false
    remove_column :users, :profile_private, :boolean, default: false, null: false
    drop_table :hire_inquiries do |t|
      t.string "budget"
      t.string "company"
      t.datetime "created_at", null: false
      t.string "email", null: false
      t.string "name", null: false
      t.string "timeline"
      t.datetime "updated_at", null: false
      t.text "work_needed", null: false
    end
  end
end
