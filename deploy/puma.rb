# One worker owns runtime session recovery and NetworkManager checkpoint state.
workers 0
threads 1, 4
port Integer(ENV.fetch("CRAFTED_ADVENTURE_PORT", "9292"), 10),
     ENV.fetch("CRAFTED_ADVENTURE_LISTEN", "127.0.0.1")
