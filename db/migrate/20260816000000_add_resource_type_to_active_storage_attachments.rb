class AddResourceTypeToActiveStorageAttachments < ActiveRecord::Migration[8.1]
  def change
    add_column :active_storage_attachments, :resource_type, :string, null: false, default: "context"
    add_index :active_storage_attachments, [ :record_type, :record_id, :name, :resource_type ],
      name: "index_active_storage_attachments_on_resource_type"
  end
end
