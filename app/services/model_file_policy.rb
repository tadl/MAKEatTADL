module ModelFilePolicy
  ZIP_TYPES = %w[application/zip application/x-zip-compressed multipart/x-zip].freeze

  # Browser and storage content types vary. Only 3MF is a ZIP container.
  def self.allowed?(filename, content_type)
    case File.extname(filename.to_s).downcase
    when ".3mf" then true
    when ".stl" then !ZIP_TYPES.include?(content_type.to_s.downcase)
    else false
    end
  end

  def self.valid_upload?(file)
    file.is_a?(ActionDispatch::Http::UploadedFile) && file.tempfile&.size.to_i.positive? &&
      allowed?(file.original_filename, file.content_type)
  end
end
