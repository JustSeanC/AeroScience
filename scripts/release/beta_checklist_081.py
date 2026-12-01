"""The existing append-only graphical beta checklist with the explicit Beta081 policy."""
import beta_release_081 as beta
from beta_checklist_080 import main

if __name__ == '__main__':
    main(policy=beta)
