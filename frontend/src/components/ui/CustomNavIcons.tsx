import React from "react";

export interface CustomIconProps extends React.SVGProps<SVGSVGElement> {
  size?: number | string;
  className?: string;
  color?: string;
}

/**
 * Home icon - CustomPainter version from three_icons.dart
 * Roof (rounded triangle) + body, minus the door
 * Scaled from 24x24 grid to match the original Dart implementation
 */
export function CustomHomeIcon({ 
  size = 28, 
  className = "", 
  color = "currentColor", 
  ...props 
}: CustomIconProps) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      className={className}
      {...props}
    >
      {/* House body with rounded corners at bottom */}
      <path
        d="M5 10L5 20.6C5 21.1 5.4 21.5 5.9 21.6C6 21.6 6.1 21.6 6.2 21.6H17.8C18.3 21.6 18.7 21.2 18.7 20.7C18.7 20.6 18.7 20.5 18.7 20.4V10"
        fill={color}
      />
      {/* Roof triangle with stroke */}
      <path
        d="M2.6 11.4L12 3.2L21.4 11.4"
        fill="none"
        stroke={color}
        strokeWidth="1.8"
        strokeLinejoin="round"
        strokeLinecap="round"
      />
      {/* House body stroke */}
      <path
        d="M5 10V20.6C5 21.1 5.4 21.5 5.9 21.6C6 21.6 6.1 21.6 6.2 21.6H17.8C18.3 21.6 18.7 21.2 18.7 20.7C18.7 20.6 18.7 20.5 18.7 20.4V10"
        stroke={color}
        strokeWidth="1.8"
        strokeLinejoin="round"
      />
    </svg>
  );
}

/**
 * Library icon - CustomPainter version from three_icons.dart
 * Two stacked pages with a rounded card and music note
 * Scaled from 24x24 grid to match the original Dart implementation
 */
export function CustomLibraryIcon({ 
  size = 28, 
  className = "", 
  color = "currentColor", 
  ...props 
}: CustomLibraryProps) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill={color}
      className={className}
      {...props}
    >
      {/* Back page */}
      <rect
        x="8.17"
        y="2.0"
        width="7.64"
        height="1.08"
        rx="0.8"
        fill={color}
      />
      
      {/* Front page */}
      <rect
        x="6.43"
        y="4.24"
        width="11.14"
        height="1.39"
        rx="1.0"
        fill={color}
      />
      
      {/* Card background */}
      <rect
        x="4.54"
        y="6.91"
        width="14.92"
        height="15.09"
        rx="2.55"
        fill={color}
      />
      
      {/* Music note in contrasting color (will be managed by background) */}
      <g opacity="0.25">
        {/* Music note beam */}
        <path
          d="M9.87 11.35L14.82 9.85L14.82 12.2L14.08 12.46L10.58 13.62Z"
          fill="black"
        />
        {/* Left stem */}
        <rect x="9.87" y="11.35" width="0.71" height="6.44" fill="black" />
        {/* Right stem */}
        <rect x="14.08" y="10.2" width="0.74" height="6.19" fill="black" />
        {/* Note heads (ellipses rotated -30 degrees) */}
        <ellipse cx="9.21" cy="18.05" rx="1.45" ry="1.1" transform="rotate(-30 9.21 18.05)" fill="black" />
        <ellipse cx="13.45" cy="16.65" rx="1.45" ry="1.1" transform="rotate(-30 13.45 16.65)" fill="black" />
      </g>
    </svg>
  );
}

/**
 * Search icon - CustomPainter version from three_icons.dart
 * Circle with search handle
 * Scaled from 24x24 grid to match the original Dart implementation
 */
export function CustomSearchIcon({ 
  size = 28, 
  className = "", 
  color = "currentColor", 
  ...props 
}: CustomIconProps) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      stroke={color}
      strokeWidth="2.0"
      strokeLinecap="round"
      className={className}
      {...props}
    >
      <circle cx="10.4" cy="10.4" r="6.6" />
      <line x1="15.4" y1="15.4" x2="21" y2="21" />
    </svg>
  );
}

type CustomLibraryProps = CustomIconProps;
