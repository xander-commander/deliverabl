class CreateSiteSettings < ActiveRecord::Migration[8.1]
  def change
    create_table :site_settings do |t|
      t.boolean :privacy_mode, null: false, default: false

      t.timestamps
    end
  end
end
