class CreateMilestonesAndItems < ActiveRecord::Migration[8.1]
  def change
    create_table :milestones do |t|
      t.references :project, null: false, foreign_key: true
      t.string :name, null: false
      t.text :description
      t.integer :status, null: false, default: 0
      t.integer :position, null: false, default: 0
      t.date :due_date
      t.timestamps
    end

    add_index :milestones, [ :project_id, :position ]

    create_table :milestone_items do |t|
      t.references :milestone, null: false, foreign_key: true
      t.string :name, null: false
      t.boolean :completed, null: false, default: false
      t.integer :position, null: false, default: 0
      t.timestamps
    end

    add_index :milestone_items, [ :milestone_id, :position ]
  end
end
