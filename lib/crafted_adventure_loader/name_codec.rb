module CraftedAdventureLoader
  # English OT and nickname fields each occupy 11 bytes outside the mon record.
  class NameCodec
    LENGTH = 11
    TERMINATOR = 0x50

    def initialize(charmap)
      @token_to_byte = {}
      @byte_to_token = {}
      charmap.each do |entry|
        token = entry.fetch(:token)
        byte = entry.fetch(:byte)
        @token_to_byte[token] = byte
        @byte_to_token[byte] ||= token
      end
      @tokens = @token_to_byte.keys.sort_by { |token| -token.length }
    end

    def encode(text)
      bytes = []
      until text.empty?
        token = @tokens.find { |candidate| text.start_with?(candidate) }
        raise ArgumentError, "Unmapped name text: #{text.inspect}" unless token

        byte = @token_to_byte.fetch(token)
        raise ArgumentError, "Name contains the terminator" if byte == TERMINATOR

        bytes << byte
        raise ArgumentError, "Name exceeds #{LENGTH - 1} encoded bytes" if bytes.length >= LENGTH

        text = text[token.length..]
      end
      bytes.fill(TERMINATOR, bytes.size...LENGTH).pack("C*")
    end

    def decode(raw)
      raise ArgumentError, "Expected #{LENGTH} name bytes" unless raw.bytesize == LENGTH

      text = raw.bytes.take_while { |byte| byte != TERMINATOR }.map do |byte|
        @byte_to_token.fetch(byte, "�")
      end.join
      { text: text, raw: raw.b }
    end
  end
end
