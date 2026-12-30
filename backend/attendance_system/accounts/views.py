import hashlib

from rest_framework import serializers, status
from rest_framework.exceptions import AuthenticationFailed
from rest_framework.response import Response
from rest_framework.throttling import SimpleRateThrottle
from rest_framework.views import APIView
from rest_framework_simplejwt.exceptions import TokenError
from rest_framework_simplejwt.tokens import RefreshToken
from rest_framework_simplejwt.views import TokenObtainPairView

from attendance.audit import audit


class LoginThrottle(SimpleRateThrottle):
    """Per (IP, username), so one campus NAT address does not lock everyone out."""
    scope = "login"

    def get_cache_key(self, request, view):
        data = request.data if isinstance(request.data, dict) else {}
        username = str(data.get("username", "")).lower()
        digest = hashlib.sha256(username.encode()).hexdigest()[:16]
        return f"throttle_login_{self.get_ident(request)}_{digest}"


class LoginView(TokenObtainPairView):
    throttle_classes = [LoginThrottle]

    def post(self, request, *args, **kwargs):
        try:
            return super().post(request, *args, **kwargs)
        except AuthenticationFailed:
            audit("login_failed", request, username=str(request.data.get("username", ""))[:150])
            raise


class MeView(APIView):
    def get(self, request):
        user = request.user
        profile = getattr(user, "student_profile", None) or getattr(user, "teacher_profile", None)
        number = getattr(profile, "student_number", None) or getattr(profile, "employee_number", "")
        return Response({"id": user.id, "username": user.username, "full_name": user.get_full_name() or user.username,
                         "role": user.role, "number": number})


class RefreshSerializer(serializers.Serializer):
    refresh = serializers.CharField()


class LogoutView(APIView):
    def post(self, request):
        data = RefreshSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        try:
            token = RefreshToken(data.validated_data["refresh"])
            if str(token.get("user_id")) == str(request.user.id):
                token.blacklist()
        except TokenError:
            pass  # already unusable
        return Response(status=status.HTTP_204_NO_CONTENT)
