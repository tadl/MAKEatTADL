require "builder"
require "csv"

class Admin::RecordExport
  BATCH_SIZE = 250

  def initialize(scope, &serialize)
    @scope = scope
    @serialize = serialize
  end

  def csv(headers)
    Enumerator.new do |stream|
      stream << CSV.generate_line(headers)
      each_batch do |rows|
        stream << CSV.generate do |csv|
          rows.each { |row| csv << row.values.map { |value| csv_value(value) } }
        end
      end
    end
  end

  def json
    Enumerator.new do |stream|
      stream << "["
      separator = ""
      each_batch do |rows|
        stream << separator + rows.map(&:to_json).join(",")
        separator = ","
      end
      stream << "]"
    end
  end

  def xml(root:, skip_types: false)
    Enumerator.new do |stream|
      chunk = +""
      xml = Builder::XmlMarkup.new(target: chunk, indent: 2)
      xml.instruct!
      xml.tag!(root, skip_types ? {} : { type: "array" }) do
        each_batch do |rows|
          rows.each do |row|
            row.to_xml(root: root.singularize, builder: xml, skip_instruct: true, skip_types: skip_types)
          end
          stream << chunk.dup
          chunk.clear
        end
      end
      stream << chunk
    end
  end

  private

  # The filters can sort by joined columns. find_each would discard that
  # order. A consistent snapshot prevents edits from shifting rows between
  # pages, and disabling the query cache lets each page be released.
  def each_batch
    @scope.model.uncached do
      @scope.model.transaction(isolation: :repeatable_read) do
        offset = 0
        loop do
          rows = @scope.offset(offset).limit(BATCH_SIZE).map(&@serialize)
          yield rows if rows.any?
          break if rows.size < BATCH_SIZE

          offset += BATCH_SIZE
        end
      end
    end
  end

  def csv_value(value)
    value.is_a?(String) && value.match?(/\A(?:[\s\uFEFF]*[=+\-@]|[\t\r\n])/) ? "'#{value}" : value
  end
end
