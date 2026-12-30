"""One error shape for the whole API: {"code": ..., "detail": ..., "fields"?: ...}."""
from rest_framework import status
from rest_framework.exceptions import APIException, ValidationError
from rest_framework.views import exception_handler as drf_handler


class DomainError(APIException):
    def __init__(self, code, detail, status_code=status.HTTP_400_BAD_REQUEST):
        self.status_code = status_code
        self.error_code = code
        super().__init__(detail, code)


MESSAGES = {
    401: ("not_authenticated", "نشست شما معتبر نیست؛ دوباره وارد شوید."),
    403: ("forbidden", "اجازه‌ی این کار را ندارید."),
    404: ("not_found", "مورد درخواستی پیدا نشد."),
    429: ("throttled", "تعداد درخواست‌ها زیاد است؛ کمی صبر کنید."),
}


def exception_handler(exc, context):
    response = drf_handler(exc, context)
    if response is None:
        return None
    if isinstance(exc, DomainError):
        response.data = {"code": exc.error_code, "detail": str(exc.detail)}
    elif isinstance(exc, ValidationError):
        response.data = {"code": "invalid", "detail": "داده‌های ارسالی معتبر نیست.", "fields": response.data}
    else:
        code, detail = MESSAGES.get(response.status_code, ("error", "خطا در پردازش درخواست."))
        response.data = {"code": code, "detail": detail}
    return response
