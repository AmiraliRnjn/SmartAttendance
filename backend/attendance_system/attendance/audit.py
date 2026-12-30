import logging

from rest_framework.throttling import BaseThrottle

logger = logging.getLogger("attendance.audit")


def audit(event, request, **detail):
    """Persist a security event. Never pass passwords or credentials in detail."""
    from .models import AuditEvent

    user = request.user if request.user.is_authenticated else None
    ip = BaseThrottle().get_ident(request)
    if "," in str(ip) or len(str(ip)) > 45:
        ip = None
    AuditEvent.objects.create(event=event, actor=user, ip=ip or None, detail=detail)
    logger.info("%s user=%s %s", event, getattr(user, "pk", None), detail)
