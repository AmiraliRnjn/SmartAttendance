from django.urls import path

from . import views

urlpatterns = [
    path("sessions/", views.SessionList.as_view()),
    path("sessions/<uuid:pk>/", views.SessionDetail.as_view()),
    path("sessions/<uuid:pk>/challenge/", views.ChallengeView.as_view()),
    path("sessions/<uuid:pk>/end/", views.EndSession.as_view()),
    path("sessions/<uuid:pk>/attendance/", views.SessionAttendance.as_view()),
    path("attendance/verify/", views.VerifyAttendance.as_view()),
    path("students/me/attendance/", views.MyAttendance.as_view()),
]
