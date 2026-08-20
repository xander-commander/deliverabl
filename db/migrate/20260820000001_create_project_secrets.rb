class CreateProjectSecrets < ActiveRecord::Migration[8.1]
  def change
    create_table :project_secrets do |t|
      t.references :project, null: false, foreign_key: true
      t.string :kind, null: false
      t.text :value_ciphertext
      t.datetime :rotated_at

      t.timestamps
    end

    add_index :project_secrets, [ :project_id, :kind ], unique: true
  end
end
