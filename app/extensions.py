"""Flask extensions, created here so blueprints can import them without cycles."""
from flask_limiter import Limiter
from flask_limiter.util import get_remote_address
from flask_wtf.csrf import CSRFProtect

csrf = CSRFProtect()                              # 13.1 C10: every POST needs the token
limiter = Limiter(key_func=get_remote_address)    # 13.7: login throttling
