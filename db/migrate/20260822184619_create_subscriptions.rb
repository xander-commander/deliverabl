class CreateSubscriptions < ActiveRecord::Migration[8.1]
  def change
    create_table :subscriptions do |t|
      t.string :stripe_subscription_id, null: false
      t.integer :status, null: false, default: 0
      t.datetime :current_period_end
      t.datetime :canceled_at
      t.boolean :cancel_at_period_end, null: false, default: false
      t.references :project, null: false, foreign_key: true, index: { unique: true }

      t.timestamps
    end
    add_index :subscriptions, :stripe_subscription_id, unique: true
  end
end
