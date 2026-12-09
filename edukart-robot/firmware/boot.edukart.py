# Starts the EdukARt firmware instead of the CyberBrick remote app.
# To go back: ./robot.sh restore
import sys

try:
    import edukart
    edukart.main()
except Exception as error:
    sys.print_exception(error)
