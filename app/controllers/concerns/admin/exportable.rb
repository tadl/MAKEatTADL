module Admin::Exportable
  private

  # Assign the Rack body directly. Rendering via send_data stringifies an
  # Enumerator instead of passing its chunks to the server.
  def stream_export(body, type:, filename: nil)
    if filename
      send_file_headers!(type: type, filename: filename)
    else
      self.content_type = type
    end
    self.response_body = body
  end
end
