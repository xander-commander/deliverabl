class CreateTermsAcceptances < ActiveRecord::Migration[8.1]
  def change
    create_table :terms_acceptances do |t|
      t.bigint :user_id, null: false
      t.integer :kind, null: false
      t.datetime :accepted_at, null: false

      t.timestamps
    end

    add_index :terms_acceptances, [ :user_id, :kind ], unique: true
    add_foreign_key :terms_acceptances, :users
  end
end
